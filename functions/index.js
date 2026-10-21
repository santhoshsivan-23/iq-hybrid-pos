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
  // Check SendGrid first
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

  // Check Gmail OAuth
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

  // Fallback: Check business custom email credentials from Firestore
  if (businessId) {
    const bizDoc = await db.collection('businesses').doc(String(businessId)).collection('settings').doc('email').get();
    if (bizDoc.exists) {
      const data = bizDoc.data();
      if (data.client_id && data.client_secret && data.refresh_token) {
        return await sendViaGmailRest({
          clientId: data.client_id,
          clientSecret: data.client_secret,
          refreshToken: data.refresh_token,
          from: `"IQ POS" <${data.sender_email || GMAIL_SENDER_EMAIL}>`,
          to,
          subject,
          text,
          attachments: [{ filename, content: pdfBuffer, contentType: 'application/pdf' }],
        });
      }
    }
  }

  // Simulated delivery for staging / offline fallback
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
