import {
  collection,
  doc,
  getDoc,
  setDoc,
  addDoc,
  serverTimestamp,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { EmailConfig, ReportJob } from '@/types';

export const reportEmailService = {
  /**
   * Fetch business email settings (Gmail OAuth / SendGrid)
   */
  async getEmailConfig(businessId = DEFAULT_BUSINESS_ID): Promise<EmailConfig> {
    const docRef = doc(db, 'businesses', businessId, 'settings', 'email');
    const snap = await getDoc(docRef);
    
    if (!snap.exists()) {
      return {
        business_id: businessId,
        is_connected: false,
        status: 'Unconfigured',
      };
    }

    const data = snap.data();
    return {
      business_id: businessId,
      sender_email: data.sender_email || '',
      client_id: data.client_id || '',
      client_secret: data.client_secret || '',
      sendgrid_api_key: data.sendgrid_api_key || '',
      is_connected: Boolean(data.is_connected || data.refresh_token),
      last_tested: data.last_tested || null,
      status: (data.status || (data.refresh_token ? 'Connected' : 'Pending')) as any,
    };
  },

  /**
   * Save email configuration (Client ID, Client Secret, SendGrid Key)
   */
  async saveEmailConfig(config: Partial<EmailConfig>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'settings', 'email');
    await setDoc(docRef, {
      ...config,
      updated_at: serverTimestamp(),
    }, { merge: true });
  },

  /**
   * Send report email directly via Cloud Function HTTP REST endpoint
   */
  async sendReportEmail(payload: {
    recipient_email: string;
    subject: string;
    message?: string;
    filename: string;
    pdf_base64: string;
    business_id?: string;
  }): Promise<{ success: boolean; message: string }> {
    const bId = payload.business_id || DEFAULT_BUSINESS_ID;
    
    // Cloud Function endpoint (or fallback to local / emulator)
    const functionUrl = import.meta.env.VITE_CLOUD_FUNCTION_EMAIL_URL ||
      `https://us-central1-iq-restaurant-pos.cloudfunctions.net/sendReportEmail`;

    try {
      const response = await fetch(functionUrl, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          business_id: bId,
          ...payload,
        }),
      });

      const result = await response.json();
      if (!response.ok || result.success === false) {
        throw new Error(result.message || 'Failed to dispatch email.');
      }
      return result;
    } catch (err: any) {
      console.warn('Direct HTTP dispatch failed, enqueuing to Firestore report_jobs queue fallback:', err);
      // Fallback: enqueue directly to Firestore report_jobs collection
      await this.queueReportJob({
        business_id: bId,
        report_type: 'SALES_REPORT',
        recipient_email: payload.recipient_email,
        file_name: payload.filename,
        file_base64: payload.pdf_base64,
        status: 'QUEUED',
        created_at: serverTimestamp(),
      });
      return { success: true, message: `Report queued for background email delivery to ${payload.recipient_email}` };
    }
  },

  /**
   * Enqueue report job in Firestore to trigger onReportJobUpdated
   */
  async queueReportJob(job: Partial<ReportJob>, businessId = DEFAULT_BUSINESS_ID): Promise<string> {
    const colRef = collection(db, 'businesses', businessId, 'report_jobs');
    const ref = await addDoc(colRef, {
      ...job,
      send_email: true,
      email_status: 'QUEUED',
      created_at: serverTimestamp(),
    });
    return ref.id;
  },

  /**
   * Initiate Google Gmail OAuth flow via popup
   */
  initiateGmailOAuth(clientId: string, businessId = DEFAULT_BUSINESS_ID): Window | null {
    const redirectUri = `${window.location.origin}/superadmin/oauth-callback`;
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

    const width = 550;
    const height = 650;
    const left = window.screen.width / 2 - width / 2;
    const top = window.screen.height / 2 - height / 2;

    return window.open(
      authUrl,
      'Google Gmail OAuth Authorization',
      `width=${width},height=${height},left=${left},top=${top},status=0,toolbar=0,location=0,menubar=0`
    );
  },
};

export default reportEmailService;
