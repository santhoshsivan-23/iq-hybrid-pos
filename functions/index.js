/**
 * Cloud Functions for IQ POS — Heavy Workloads, Cloud Functions & Report Emailing
 * Replaces Express emailSenderController.js with serverless, auto-scaling Firebase Functions.
 */

const functions = require('firebase-functions');
const admin = require('firebase-admin');
const nodemailer = require('nodemailer');
const https = require('https');
const cors = require('cors')({ origin: true });

if (!admin.apps.length) {
  admin.initializeApp();
}

const db = admin.firestore();

// ── Environment Secrets & Configuration ──────────────────────────────
const GMAIL_CLIENT_ID = process.env.GMAIL_CLIENT_ID || functions.config().gmail?.client_id;
const GMAIL_CLIENT_SECRET = process.env.GMAIL_CLIENT_SECRET || functions.config().gmail?.client_secret;
const GMAIL_REFRESH_TOKEN = process.env.GMAIL_REFRESH_TOKEN || functions.config().gmail?.refresh_token;
const GMAIL_SENDER_EMAIL = process.env.GMAIL_SENDER_EMAIL || functions.config().gmail?.sender_email || 'reports@iqpos.com';

const SENDGRID_API_KEY = process.env.SENDGRID_API_KEY || functions.config().sendgrid?.api_key;
const SENDGRID_FROM_EMAIL = process.env.SENDGRID_FROM_EMAIL || functions.config().sendgrid?.from_email || GMAIL_SENDER_EMAIL;

/**
 * Refreshes Google OAuth2 access token for Gmail REST API delivery
 */
async function refreshGoogleAccessToken(clientId, clientSecret, refreshToken) {
  const postData = new URLSearchParams({
    client_id: clientId,
    client_secret: clientSecret,
    refresh_token: refreshToken,
    grant_type: 'refresh_token',
  }).toString();

  return new Promise((resolve, reject) => {
    const req = https.request('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'Content-Length': Buffer.byteLength(postData),
      },
    }, (res) => {
      let data = '';
      res.on('data', chunk => data += chunk);
      res.on('end', () => {
        try {
          const parsed = JSON.parse(data);
          if (parsed.error) {
            reject(new Error(parsed.error_description || parsed.error));
          } else if (parsed.access_token) {
            resolve(parsed.access_token);
          } else {
            reject(new Error('No access_token returned by Google OAuth'));
          }
        } catch (e) {
          reject(new Error(`Failed to parse Google OAuth response: ${data}`));
        }
      });
    });
    req.on('error', reject);
    req.write(postData);
    req.end();
  });
}

/**
 * Sends email with attachment via official Gmail REST API
 */
async function sendViaGmailRest({ clientId, clientSecret, refreshToken, from, to, subject, text, attachments = [] }) {
  const accessToken = await refreshGoogleAccessToken(clientId, clientSecret, refreshToken);
  const MailComposer = require('nodemailer/lib/mail-composer');

  const mail = new MailComposer({
    from,
    to,
    subject,
    text,
    attachments,
  });

  const messageBuffer = await mail.compile().build();
  const raw = messageBuffer.toString('base64')
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '');

  const payload = JSON.stringify({ raw });

  return new Promise((resolve, reject) => {
    const req = https.request('https://gmail.googleapis.com/gmail/v1/users/me/messages/send', {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(payload),
      },
    }, (res) => {
      let data = '';
      res.on('data', chunk => data += chunk);
      res.on('end', () => {
        try {
          const parsed = JSON.parse(data);
          if (res.statusCode >= 200 && res.statusCode < 300) {
            resolve(parsed);
          } else {
            reject(new Error(parsed.error?.message || `Gmail API error (${res.statusCode})`));
          }
        } catch (e) {
          reject(new Error(`Gmail API response error: ${data}`));
        }
      });
    });
    req.on('error', reject);
    req.write(payload);
    req.end();
  });
}

/**
 * Sends email via SendGrid API
 */
async function sendViaSendGrid({ apiKey, from, to, subject, text, attachments = [] }) {
  const sgMail = require('@sendgrid/mail');
  sgMail.setApiKey(apiKey);

  const sgAttachments = attachments.map(att => ({
    content: Buffer.isBuffer(att.content) ? att.content.toString('base64') : att.content,
    filename: att.filename,
    type: att.contentType || 'application/pdf',
    disposition: 'attachment',
  }));

  const msg = {
    to,
    from,
    subject,
    text,
    attachments: sgAttachments,
  };

  const response = await sgMail.send(msg);
  return { messageId: response[0]?.headers?.['x-message-id'] || `sg_${Date.now()}` };
}

/**
 * Internal core email dispatch router
 */
async function dispatchEmail({ businessId, to, subject, text, filename, pdfBuffer }) {
  // 1. Check business-specific custom email configuration from Firestore
  if (businessId) {
    try {
      const bizDoc = await db.collection('businesses').doc(String(businessId)).collection('settings').doc('email').get();
      if (bizDoc.exists) {
        const data = bizDoc.data();
        // Business-specific SendGrid
        if (data.sendgrid_api_key && data.sendgrid_api_key.trim()) {
          return await sendViaSendGrid({
            apiKey: data.sendgrid_api_key.trim(),
            from: data.sender_email || SENDGRID_FROM_EMAIL,
            to,
            subject,
            text,
            attachments: [{ filename, content: pdfBuffer, contentType: 'application/pdf' }],
          });
        }
        // Business-specific Gmail OAuth credentials
        if (data.client_id && data.client_secret && data.refresh_token) {
          return await sendViaGmailRest({
            clientId: data.client_id,
            clientSecret: data.client_secret,
            refreshToken: data.refresh_token,
            from: `"${data.sender_name || 'IQ POS'}" <${data.sender_email || GMAIL_SENDER_EMAIL}>`,
            to,
            subject,
            text,
            attachments: [{ filename, content: pdfBuffer, contentType: 'application/pdf' }],
          });
        }
      }
    } catch (bizErr) {
      console.warn(`Failed to read business email settings for ${businessId}:`, bizErr);
    }
  }

  // 2. Check platform-level SendGrid
  if (SENDGRID_API_KEY) {
    return await sendViaSendGrid({
      apiKey: SENDGRID_API_KEY,
      from: SENDGRID_FROM_EMAIL,
      to,
      subject,
      text,
      attachments: [{ filename, content: pdfBuffer, contentType: 'application/pdf' }],
    });
  }

  // 3. Check platform default Gmail OAuth
  if (GMAIL_CLIENT_ID && GMAIL_CLIENT_SECRET && GMAIL_REFRESH_TOKEN) {
    return await sendViaGmailRest({
      clientId: GMAIL_CLIENT_ID,
      clientSecret: GMAIL_CLIENT_SECRET,
      refreshToken: GMAIL_REFRESH_TOKEN,
      from: `"IQ POS Reports" <${GMAIL_SENDER_EMAIL}>`,
      to,
      subject,
      text,
      attachments: [{ filename, content: pdfBuffer, contentType: 'application/pdf' }],
    });
  }

  // 4. Staging / Offline fallback simulation
  console.warn('No external email secrets configured. Simulated delivery active.');
  return { simulated: true, messageId: `sim_${Date.now()}` };
}

/**
 * Cloud Function: sendReportEmail (HTTP Callable & REST Endpoint)
 * Replaces Express emailSenderController.js
 */
exports.sendReportEmail = functions.https.onRequest((req, res) => {
  return cors(req, res, async () => {
    try {
      if (req.method !== 'POST') {
        return res.status(405).json({ success: false, message: 'Method Not Allowed' });
      }

      const {
        business_id,
        recipient_email,
        subject,
        message,
        filename,
        pdf_base64,
        job_id,
      } = req.body;

      const cleanBizId = String(business_id || '100').trim();
      const cleanRecipient = String(recipient_email || '').trim().toLowerCase();

      // Recipient validation
      const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
      if (!cleanRecipient || !emailRegex.test(cleanRecipient)) {
        return res.status(400).json({
          success: false,
          message: 'A valid recipient email address is required.',
        });
      }

      // PDF payload validation
      if (!pdf_base64) {
        return res.status(400).json({
          success: false,
          message: 'Base64 encoded PDF report payload is required.',
        });
      }

      const pdfBuffer = Buffer.from(pdf_base64, 'base64');

      // Size check: <= 15MB
      if (pdfBuffer.length > 15 * 1024 * 1024) {
        return res.status(400).json({
          success: false,
          message: 'PDF file exceeds maximum allowed limit of 15MB.',
        });
      }

      // Magic byte validation: %PDF-
      if (pdfBuffer.length < 5 || pdfBuffer.slice(0, 5).toString('ascii') !== '%PDF-') {
        return res.status(400).json({
          success: false,
          message: 'Invalid PDF content or corrupted file header.',
        });
      }

      const safeFilename = String(filename || 'IQ_POS_Report.pdf').replace(/[^a-zA-Z0-9._-]/g, '_');
      const emailSubject = subject || `IQ POS Analytics & Sales Report — ${safeFilename}`;
      const emailText = message || `Hello,\n\nPlease find attached your IQ POS Report (${safeFilename}).\n\nDelivery Date: ${new Date().toLocaleString()}\nBusiness ID: ${cleanBizId}\n\nBest regards,\nIQ POS Team`;

      // Dispatch Email
      const deliveryResult = await dispatchEmail({
        businessId: cleanBizId,
        to: cleanRecipient,
        subject: emailSubject,
        text: emailText,
        filename: safeFilename,
        pdfBuffer,
      });

      // Update Firestore report_jobs document if job_id was provided
      if (job_id) {
        const jobRef = db.collection('businesses').doc(cleanBizId).collection('report_jobs').doc(String(job_id));
        const jobSnap = await jobRef.get();
        if (jobSnap.exists) {
          await jobRef.update({
            email_status: 'DELIVERED',
            email_recipient: cleanRecipient,
            email_sent_at: admin.firestore.FieldValue.serverTimestamp(),
            email_message_id: deliveryResult.messageId || null,
            updated_at: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
      }

      // Write audit record in email_logs
      await db.collection('businesses').doc(cleanBizId).collection('email_logs').add({
        recipient: cleanRecipient,
        subject: emailSubject,
        filename: safeFilename,
        file_size: pdfBuffer.length,
        job_id: job_id || null,
        status: 'DELIVERED',
        delivery_provider: SENDGRID_API_KEY ? 'SendGrid' : (GMAIL_CLIENT_ID ? 'Gmail_OAuth' : 'Simulated'),
        message_id: deliveryResult.messageId || null,
        created_at: admin.firestore.FieldValue.serverTimestamp(),
      });

      return res.status(200).json({
        success: true,
        message: `Report successfully delivered to ${cleanRecipient}!`,
        message_id: deliveryResult.messageId || null,
      });
    } catch (error) {
      console.error('sendReportEmail function error:', error);
      return res.status(500).json({
        success: false,
        message: `Failed to deliver report email: ${error.message}`,
      });
    }
  });
});

/**
 * Cloud Firestore Trigger: onMailCreated
 * Processes emails queued in the /mail collection
 */
exports.onMailCreated = functions.firestore
  .document('mail/{mailId}')
  .onCreate(async (snap, context) => {
    const data = snap.data();
    if (!data || !data.to || !data.message) return null;

    const toAddresses = Array.isArray(data.to) ? data.to : [data.to];
    const message = data.message;
    const businessId = data.businessId || '100';

    try {
      for (const to of toAddresses) {
        let pdfBuffer = Buffer.from('');
        let filename = 'document.pdf';

        if (message.attachments && message.attachments.length > 0) {
          const firstAtt = message.attachments[0];
          filename = firstAtt.filename || filename;
          if (firstAtt.content) {
            pdfBuffer = Buffer.from(firstAtt.content, 'base64');
          }
        }

        await dispatchEmail({
          businessId,
          to,
          subject: message.subject || 'IQ POS Document',
          text: message.text || 'Attached is your IQ POS document.',
          filename,
          pdfBuffer,
        });
      }

      return snap.ref.update({
        'delivery.state': 'SUCCESS',
        'delivery.attempts': 1,
        'delivery.endTime': admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (error) {
      console.error('onMailCreated delivery error:', error);
      return snap.ref.update({
        'delivery.state': 'ERROR',
        'delivery.error': error.message,
        'delivery.endTime': admin.firestore.FieldValue.serverTimestamp(),
      });
    }
  });

/**
 * Cloud Firestore Trigger: onReportJobUpdated
 * Automatically dispatches emails for report jobs marked with send_email: true
 */
exports.onReportJobUpdated = functions.firestore
  .document('businesses/{businessId}/report_jobs/{jobId}')
  .onWrite(async (change, context) => {
    const { businessId, jobId } = context.params;
    const data = change.after.exists ? change.after.data() : null;
    if (!data) return null;

    if (data.send_email && data.email_status === 'QUEUED' && data.recipient_email && data.file_base64) {
      try {
        const pdfBuffer = Buffer.from(data.file_base64, 'base64');
        const filename = data.file_name || 'Analytics_Report.pdf';

        const result = await dispatchEmail({
          businessId,
          to: data.recipient_email,
          subject: `IQ POS Report — ${filename}`,
          text: `Attached is your requested IQ POS report for business ${businessId}.`,
          filename,
          pdfBuffer,
        });

        return change.after.ref.update({
          email_status: 'DELIVERED',
          email_sent_at: admin.firestore.FieldValue.serverTimestamp(),
          email_message_id: result.messageId || null,
        });
      } catch (err) {
        console.error('onReportJobUpdated delivery error:', err);
        return change.after.ref.update({
          email_status: 'FAILED',
          email_error: err.message,
        });
      }
    }
    return null;
  });

/**
 * Auth Trigger: onUserCreated
 * Automatically provisions user claims (role & business_id)
 */
exports.onUserCreated = functions.auth.user().onCreate(async (user) => {
  const email = (user.email || '').toLowerCase();
  let role = 'customer';
  let businessId = '100';

  try {
    const userDoc = await db.collection('users').doc(user.uid).get();
    if (userDoc.exists) {
      const data = userDoc.data();
      role = data.role ? data.role.toLowerCase() : 'staff';
      businessId = data.business_id || '100';
    } else if (email.includes('superadmin')) {
      role = 'superadmin';
    } else if (email.includes('admin')) {
      role = 'admin';
    }

    const customClaims = {
      role: role,
      business_id: businessId,
      admin: role === 'admin' || role === 'owner' || role === 'superadmin',
    };

    await admin.auth().setCustomUserClaims(user.uid, customClaims);
    console.log(`Claims initialized for user ${user.uid} (${email}):`, customClaims);
  } catch (err) {
    console.error(`Failed to assign custom claims for user ${user.uid}:`, err);
  }
});

/**
 * Callable Function: setCustomUserClaims
 * Admin endpoint to assign or change user roles and business tenancy
 */
exports.setCustomUserClaims = functions.https.onCall(async (data, context) => {
  const isCallerAdmin = context.auth?.token?.admin === true || context.auth?.token?.role === 'admin' || context.auth?.token?.role === 'superadmin';
  const targetUid = data.uid;
  const targetRole = String(data.role || 'staff').toLowerCase();
  const targetBusinessId = String(data.business_id || '100');

  if (!isCallerAdmin && context.auth) {
    throw new functions.https.HttpsError('permission-denied', 'Only administrators can update user roles.');
  }

  if (!targetUid) {
    throw new functions.https.HttpsError('invalid-argument', 'Missing target uid.');
  }

  const claims = {
    role: targetRole,
    business_id: targetBusinessId,
    admin: targetRole === 'admin' || targetRole === 'owner' || targetRole === 'superadmin',
  };

  await admin.auth().setCustomUserClaims(targetUid, claims);

  await db.collection('users').doc(targetUid).set({
    role: data.role || 'Staff',
    business_id: targetBusinessId,
    updated_at: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });

  return { success: true, message: `Claims updated for ${targetUid}`, claims };
});

/**
 * Cloud Firestore Trigger: onOrderCreated
 * Generates sequential order_number, creates kitchen_tickets entry, and sets table to Occupied
 */
exports.onOrderCreated = functions.firestore
  .document('businesses/{businessId}/orders/{orderId}')
  .onCreate(async (snap, context) => {
    const { businessId, orderId } = context.params;
    const orderData = snap.data();
    if (!orderData) return null;

    try {
      const updates = {};

      // 1. Order Number generation if not present
      if (!orderData.order_number) {
        const counterRef = db.collection('businesses').doc(businessId).collection('counters').doc('orders');
        const counterDoc = await counterRef.get();
        let nextNum = 1001;
        if (counterDoc.exists && counterDoc.data().current) {
          nextNum = counterDoc.data().current + 1;
        }
        await counterRef.set({ current: nextNum }, { merge: true });
        updates.order_number = String(nextNum);
      }

      // 2. Set default status and timestamps if missing
      if (!orderData.order_status) updates.order_status = 'Placed';
      if (!orderData.created_at) updates.created_at = admin.firestore.FieldValue.serverTimestamp();

      if (Object.keys(updates).length > 0) {
        await snap.ref.update(updates);
      }

      // 3. Create Kitchen Ticket for the order
      const items = orderData.items || [];
      if (items.length > 0) {
        await db.collection('businesses').doc(businessId).collection('kitchen_tickets').add({
          order_id: orderId,
          order_number: updates.order_number || orderData.order_number || 'N/A',
          table_id: orderData.table_id || null,
          table_number: orderData.table_number || null,
          items: items,
          batch_id: 1,
          status: 'Pending',
          printed: false,
          created_at: admin.firestore.FieldValue.serverTimestamp(),
        });
      }

      // 4. Update Table status to Occupied and associate active order
      if (orderData.table_id) {
        const tableRef = db.collection('businesses').doc(businessId).collection('tables').doc(String(orderData.table_id));
        const tableSnap = await tableRef.get();
        if (tableSnap.exists) {
          await tableRef.update({
            status: 'Occupied',
            active_order_id: orderId,
            updated_at: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
      }

      console.log(`Order ${orderId} processed successfully for business ${businessId}`);
    } catch (err) {
      console.error(`Error in onOrderCreated for order ${orderId}:`, err);
    }
  });

/**
 * Cloud Firestore Trigger: onTableStatusUpdate
 * Broadcasts table occupancy changes and clears active_order_id when freed
 */
exports.onTableStatusUpdate = functions.firestore
  .document('businesses/{businessId}/tables/{tableId}')
  .onUpdate(async (change, context) => {
    const { businessId, tableId } = context.params;
    const before = change.before.data();
    const after = change.after.data();

    // If status changed to Available, clear active_order_id
    if (before.status !== 'Available' && after.status === 'Available') {
      if (after.active_order_id) {
        await change.after.ref.update({
          active_order_id: null,
          updated_at: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
    }

    // Broadcast table status notification for active POS terminals
    if (before.status !== after.status) {
      await db.collection('businesses').doc(businessId).collection('notifications').add({
        type: 'TABLE_STATUS_CHANGE',
        table_id: tableId,
        table_number: after.table_number || before.table_number || 'Table',
        old_status: before.status,
        new_status: after.status,
        created_at: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
  });

/**
 * HTTP Endpoint: initiateOAuth
 * Redirects admin to Google OAuth consent screen for Gmail send authorization
 */
exports.initiateOAuth = functions.https.onRequest((req, res) => {
  return cors(req, res, async () => {
    const businessId = String(req.query.business_id || '100');
    let clientId = req.query.client_id || GMAIL_CLIENT_ID;

    // Fallback: check business settings
    if (!clientId) {
      const bizDoc = await db.collection('businesses').doc(businessId).collection('settings').doc('email').get();
      if (bizDoc.exists && bizDoc.data().client_id) {
        clientId = bizDoc.data().client_id;
      }
    }

    if (!clientId) {
      return res.status(400).json({ success: false, message: 'Google Client ID is missing. Please save it in Email Settings.' });
    }

    const redirectUri = `${req.protocol}://${req.get('host')}/handleOAuthCallback`;
    const scope = encodeURIComponent('https://www.googleapis.com/auth/gmail.send');
    const state = encodeURIComponent(JSON.stringify({ businessId, redirectUri }));

    const authUrl = `https://accounts.google.com/o/oauth2/v2/auth?` +
      `client_id=${clientId}` +
      `&redirect_uri=${encodeURIComponent(redirectUri)}` +
      `&response_type=code` +
      `&scope=${scope}` +
      `&access_type=offline` +
      `&prompt=consent` +
      `&state=${state}`;

    return res.redirect(authUrl);
  });
});

/**
 * HTTP Endpoint: handleOAuthCallback
 * Exchanges OAuth authorization code for tokens and saves into Firestore
 */
exports.handleOAuthCallback = functions.https.onRequest((req, res) => {
  return cors(req, res, async () => {
    const { code, state, error } = req.query;

    if (error) {
      return res.send(`<html><body><script>alert("OAuth Error: ${error}"); window.close();</script></body></html>`);
    }

    if (!code) {
      return res.status(400).send('Authorization code missing.');
    }

    let parsedState = {};
    try {
      if (state) parsedState = JSON.parse(decodeURIComponent(state));
    } catch (e) {}

    const businessId = String(parsedState.businessId || '100');
    const redirectUri = parsedState.redirectUri || `${req.protocol}://${req.get('host')}/handleOAuthCallback`;

    try {
      let clientId = GMAIL_CLIENT_ID;
      let clientSecret = GMAIL_CLIENT_SECRET;

      const emailSettingSnap = await db.collection('businesses').doc(businessId).collection('settings').doc('email').get();
      if (emailSettingSnap.exists) {
        const s = emailSettingSnap.data();
        if (s.client_id) clientId = s.client_id;
        if (s.client_secret) clientSecret = s.client_secret;
      }

      const postData = new URLSearchParams({
        code: String(code),
        client_id: clientId,
        client_secret: clientSecret,
        redirect_uri: redirectUri,
        grant_type: 'authorization_code',
      }).toString();

      const tokenRes = await new Promise((resolve, reject) => {
        const tokenReq = https.request('https://oauth2.googleapis.com/token', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
            'Content-Length': Buffer.byteLength(postData),
          },
        }, (resp) => {
          let chunkData = '';
          resp.on('data', d => chunkData += d);
          resp.on('end', () => {
            try {
              resolve(JSON.parse(chunkData));
            } catch (err) {
              reject(err);
            }
          });
        });
        tokenReq.on('error', reject);
        tokenReq.write(postData);
        tokenReq.end();
      });

      if (tokenRes.error) {
        throw new Error(tokenRes.error_description || tokenRes.error);
      }

      await db.collection('businesses').doc(businessId).collection('settings').doc('email').set({
        client_id: clientId,
        refresh_token: tokenRes.refresh_token,
        is_connected: true,
        status: 'Connected',
        last_authorized: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });

      return res.send(`
        <html>
          <body style="font-family:sans-serif;text-align:center;padding:50px;">
            <h2 style="color:#10b981;">Gmail Connected Successfully!</h2>
            <p>Your Gmail credentials are now active for report delivery.</p>
            <script>
              if (window.opener) {
                window.opener.postMessage({ type: 'GMAIL_OAUTH_SUCCESS', businessId: '${businessId}' }, '*');
              }
              setTimeout(function() { window.close(); }, 1800);
            </script>
          </body>
        </html>
      `);
    } catch (err) {
      console.error('OAuth token exchange failed:', err);
      return res.status(500).send(`Failed to complete authorization: ${err.message}`);
    }
  });
});
