import React, { useState, useEffect } from 'react';
import jsPDF from 'jspdf';
import { pdfService } from '@/services/pdfService';
import { reportEmailService } from '@/services/reportEmailService';
import { doc, onSnapshot } from 'firebase/firestore';
import { db } from '@/config/firebase';
import {
  X,
  Mail,
  Eye,
  Download,
  Send,
  CheckCircle2,
  AlertCircle,
  Clock,
  Sparkles,
} from 'lucide-react';

interface EmailReportModalProps {
  isOpen: boolean;
  onClose: () => void;
  title: string;
  defaultFilename: string;
  defaultSubject: string;
  getPdfDoc: () => jsPDF;
  businessId: string;
  defaultRecipientEmail?: string;
}

export const EmailReportModal: React.FC<EmailReportModalProps> = ({
  isOpen,
  onClose,
  title,
  defaultFilename,
  defaultSubject,
  getPdfDoc,
  businessId,
  defaultRecipientEmail = '',
}) => {
  const [recipient, setRecipient] = useState(defaultRecipientEmail);
  const [subject, setSubject] = useState(defaultSubject);
  const [message, setMessage] = useState(
    'Hello,\n\nPlease find attached the requested report from IQ Restaurant POS.\n\nBest regards,\nIQ POS Team'
  );

  const [isSending, setIsSending] = useState(false);
  const [deliveryStatus, setDeliveryStatus] = useState<'IDLE' | 'QUEUED' | 'DELIVERED' | 'FAILED'>('IDLE');
  const [statusMessage, setStatusMessage] = useState('');
  const [activeJobId, setActiveJobId] = useState<string | null>(null);

  useEffect(() => {
    if (defaultRecipientEmail) {
      setRecipient(defaultRecipientEmail);
    }
  }, [defaultRecipientEmail]);

  // Real-time Firestore listener on the report job for live delivery status updates
  useEffect(() => {
    if (!activeJobId || !businessId) return;

    const jobDocRef = doc(db, 'businesses', businessId, 'report_jobs', activeJobId);
    const unsub = onSnapshot(jobDocRef, (snap) => {
      if (snap.exists()) {
        const data = snap.data();
        const status = data.email_status || data.status;
        if (status === 'DELIVERED') {
          setDeliveryStatus('DELIVERED');
          setStatusMessage(`Report delivered successfully to ${data.recipient_email || recipient}!`);
          setIsSending(false);
        } else if (status === 'FAILED') {
          setDeliveryStatus('FAILED');
          setStatusMessage(data.email_error || data.error_message || 'Delivery failed. Check email settings.');
          setIsSending(false);
        } else if (status === 'QUEUED') {
          setDeliveryStatus('QUEUED');
          setStatusMessage('Queued in Cloud Functions background worker…');
        }
      }
    });

    return () => unsub();
  }, [activeJobId, businessId, recipient]);

  if (!isOpen) return null;

  const handlePreview = () => {
    try {
      const doc = getPdfDoc();
      pdfService.previewPdf(doc);
    } catch (err: any) {
      alert(`Failed to preview PDF: ${err.message}`);
    }
  };

  const handleDownload = () => {
    try {
      const doc = getPdfDoc();
      pdfService.downloadPdf(doc, defaultFilename);
    } catch (err: any) {
      alert(`Failed to download PDF: ${err.message}`);
    }
  };

  const handleSendEmail = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!recipient.trim()) {
      setStatusMessage('Please enter a recipient email.');
      setDeliveryStatus('FAILED');
      return;
    }

    setIsSending(true);
    setDeliveryStatus('QUEUED');
    setStatusMessage('Generating PDF payload & queueing dispatch…');

    try {
      const pdf = getPdfDoc();
      const base64 = pdfService.getBase64(pdf);

      // Queue the job in Firestore which triggers onReportJobUpdated in real-time
      const jobId = await reportEmailService.queueReportJob(
        {
          business_id: businessId,
          report_type: 'EXECUTIVE_REPORT',
          recipient_email: recipient.trim(),
          file_name: defaultFilename,
          file_base64: base64,
          status: 'QUEUED',
        },
        businessId
      );

      setActiveJobId(jobId);

      // Also attempt direct HTTP invocation for instant delivery response
      reportEmailService
        .sendReportEmail({
          business_id: businessId,
          recipient_email: recipient.trim(),
          subject: subject.trim(),
          message: message.trim(),
          filename: defaultFilename,
          pdf_base64: base64,
        })
        .then((res) => {
          if (res.success) {
            setDeliveryStatus('DELIVERED');
            setStatusMessage(`Report delivered directly to ${recipient}!`);
            setIsSending(false);
          }
        })
        .catch((httpErr) => {
          // Cloud Firestore background worker will process the queued job
          console.log('Direct HTTP dispatch deferred to Firestore background worker:', httpErr);
        });
    } catch (err: any) {
      console.error('Email send error:', err);
      setDeliveryStatus('FAILED');
      setStatusMessage(err.message || 'Error preparing PDF report.');
      setIsSending(false);
    }
  };

  return (
    <div className="admin-modal-backdrop" onClick={onClose}>
      <div
        className="admin-modal-card animate-fade-in"
        style={{ maxWidth: '540px', width: '100%' }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="admin-modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <div
              style={{
                width: '32px',
                height: '32px',
                borderRadius: '8px',
                background: 'rgba(16, 185, 129, 0.12)',
                color: 'var(--primary)',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <Mail size={18} />
            </div>
            <div>
              <h3 className="admin-modal-title">{title}</h3>
              <p style={{ fontSize: '12px', color: 'var(--text-muted)' }}>
                {defaultFilename} · Client-side PDF generation & Cloud Email
              </p>
            </div>
          </div>
          <button
            onClick={onClose}
            style={{
              background: 'none',
              border: 'none',
              cursor: 'pointer',
              color: 'var(--text-muted)',
              padding: '4px',
            }}
          >
            <X size={18} />
          </button>
        </div>

        {/* Live Delivery Status Banner */}
        {deliveryStatus !== 'IDLE' && (
          <div
            style={{
              margin: '0 20px 14px',
              padding: '12px 14px',
              borderRadius: '8px',
              display: 'flex',
              alignItems: 'center',
              gap: '10px',
              fontSize: '13px',
              fontWeight: 600,
              background:
                deliveryStatus === 'DELIVERED'
                  ? '#ecfdf5'
                  : deliveryStatus === 'FAILED'
                  ? '#fef2f2'
                  : '#eff6ff',
              color:
                deliveryStatus === 'DELIVERED'
                  ? '#065f46'
                  : deliveryStatus === 'FAILED'
                  ? '#991b1b'
                  : '#1e40af',
              border: `1px solid ${
                deliveryStatus === 'DELIVERED'
                  ? '#a7f3d0'
                  : deliveryStatus === 'FAILED'
                  ? '#fecaca'
                  : '#bfdbfe'
              }`,
            }}
          >
            {deliveryStatus === 'QUEUED' && (
              <span className="spinner-primary" style={{ width: '16px', height: '16px' }} />
            )}
            {deliveryStatus === 'DELIVERED' && <CheckCircle2 size={18} />}
            {deliveryStatus === 'FAILED' && <AlertCircle size={18} />}
            <div style={{ flex: 1 }}>
              <div style={{ textTransform: 'uppercase', fontSize: '11px', letterSpacing: '0.5px' }}>
                Status: {deliveryStatus}
              </div>
              <div style={{ fontSize: '12.5px', marginTop: '2px', fontWeight: 500 }}>
                {statusMessage}
              </div>
            </div>
          </div>
        )}

        {/* Form Body */}
        <form onSubmit={handleSendEmail}>
          <div className="admin-modal-body" style={{ padding: '0 20px 20px' }}>
            <div className="admin-form-group">
              <label className="admin-form-label">Recipient Email Address *</label>
              <input
                type="email"
                className="admin-form-input"
                placeholder="e.g. owner@restaurant.com"
                value={recipient}
                onChange={(e) => setRecipient(e.target.value)}
                required
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-form-label">Subject Line</label>
              <input
                type="text"
                className="admin-form-input"
                value={subject}
                onChange={(e) => setSubject(e.target.value)}
                required
              />
            </div>

            <div className="admin-form-group">
              <label className="admin-form-label">Email Message</label>
              <textarea
                className="admin-form-input"
                rows={3}
                value={message}
                onChange={(e) => setMessage(e.target.value)}
              />
            </div>

            {/* Quick PDF Actions: Preview & Download */}
            <div
              style={{
                display: 'flex',
                gap: '10px',
                marginTop: '16px',
                padding: '12px',
                background: '#f8fafc',
                borderRadius: '8px',
                border: '1px solid var(--border)',
              }}
            >
              <button
                type="button"
                className="admin-btn admin-btn-secondary"
                style={{ flex: 1, justifyContent: 'center' }}
                onClick={handlePreview}
              >
                <Eye size={15} />
                <span>Preview PDF</span>
              </button>

              <button
                type="button"
                className="admin-btn admin-btn-secondary"
                style={{ flex: 1, justifyContent: 'center' }}
                onClick={handleDownload}
              >
                <Download size={15} />
                <span>Download</span>
              </button>
            </div>
          </div>

          {/* Modal Footer */}
          <div className="admin-modal-footer">
            <button
              type="button"
              className="admin-btn admin-btn-secondary"
              onClick={onClose}
              disabled={isSending}
            >
              Close
            </button>

            <button
              type="submit"
              className="admin-btn admin-btn-primary"
              disabled={isSending}
              style={{ display: 'flex', alignItems: 'center', gap: '6px' }}
            >
              {isSending ? (
                <>
                  <span className="spinner-primary" style={{ width: '14px', height: '14px' }} />
                  <span>Sending Report…</span>
                </>
              ) : (
                <>
                  <Send size={15} />
                  <span>Email to Owner</span>
                </>
              )}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};

export default EmailReportModal;
