import {
  collection,
  doc,
  getDocs,
  addDoc,
  updateDoc,
  deleteDoc,
  query,
  orderBy,
  onSnapshot,
  serverTimestamp,
  Unsubscribe,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';
import { Terminal, TerminalType } from '@/types';

export const terminalService = {
  /**
   * Fetch all registered terminals for business
   */
  async getTerminals(businessId = DEFAULT_BUSINESS_ID): Promise<Terminal[]> {
    const colRef = collection(db, 'businesses', businessId, 'terminals');
    const q = query(colRef, orderBy('terminal_name', 'asc'));
    const snap = await getDocs(q);
    return snap.docs.map((d) => ({
      id: d.id,
      ...d.data(),
    } as Terminal));
  },

  /**
   * Add a new terminal
   */
  async addTerminal(
    terminalName: string,
    terminalType: TerminalType = 'Sub',
    createdBy = 'Admin',
    businessId = DEFAULT_BUSINESS_ID
  ): Promise<Terminal> {
    const colRef = collection(db, 'businesses', businessId, 'terminals');
    // Generate 6-digit terminal code
    const terminalCode = Math.floor(100000 + Math.random() * 900000).toString();

    const payload = {
      terminal_name: terminalName.trim(),
      terminal_code: terminalCode,
      terminal_type: terminalType,
      status: 'Active' as const,
      print_receipt: true,
      created_by_username: createdBy,
      last_active: serverTimestamp(),
      created_at: serverTimestamp(),
      updated_at: serverTimestamp(),
    };

    const ref = await addDoc(colRef, payload);
    return { id: ref.id, ...payload };
  },

  /**
   * Update terminal details
   */
  async updateTerminal(id: string, data: Partial<Terminal>, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'terminals', id);
    await updateDoc(docRef, {
      ...data,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Toggle terminal active/inactive status
   */
  async toggleTerminalStatus(id: string, currentStatus: 'Active' | 'Inactive', businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'terminals', id);
    const newStatus = currentStatus === 'Active' ? 'Inactive' : 'Active';
    await updateDoc(docRef, {
      status: newStatus,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Toggle print receipt setting
   */
  async updatePrintReceipt(id: string, printReceipt: boolean, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'terminals', id);
    await updateDoc(docRef, {
      print_receipt: printReceipt,
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Real-time listener for terminals collection
   */
  subscribeToTerminals(
    onUpdate: (terminals: Terminal[]) => void,
    businessId = DEFAULT_BUSINESS_ID
  ): Unsubscribe {
    const colRef = collection(db, 'businesses', businessId, 'terminals');
    const q = query(colRef, orderBy('terminal_name', 'asc'));

    return onSnapshot(
      q,
      (snap) => {
        const list = snap.docs.map((d) => ({
          id: d.id,
          ...d.data(),
        })) as Terminal[];
        onUpdate(list);
      },
      (err) => {
        console.error('subscribeToTerminals error:', err);
      }
    );
  },

  /**
   * Periodic heartbeat update (last_active: serverTimestamp())
   */
  async sendTerminalHeartbeat(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'terminals', id);
    await updateDoc(docRef, {
      last_active: serverTimestamp(),
      updated_at: serverTimestamp(),
    });
  },

  /**
   * Starts a 60-second recurring heartbeat interval for an active terminal
   */
  startTerminalHeartbeat(id: string, businessId = DEFAULT_BUSINESS_ID): () => void {
    // Send immediate initial ping
    this.sendTerminalHeartbeat(id, businessId).catch(() => {});

    const interval = setInterval(() => {
      this.sendTerminalHeartbeat(id, businessId).catch((err) => {
        console.warn(`Heartbeat ping failed for terminal ${id}:`, err);
      });
    }, 60000);

    return () => clearInterval(interval);
  },

  /**
   * Checks if terminal sent a heartbeat within the last 120 seconds
   */
  isTerminalOnline(terminal: Terminal): boolean {
    if (terminal.status !== 'Active') return false;
    if (!terminal.last_active) return false;

    try {
      const lastActiveMs = terminal.last_active.toMillis
        ? terminal.last_active.toMillis()
        : new Date(terminal.last_active).getTime();
      const diffSeconds = (Date.now() - lastActiveMs) / 1000;
      return diffSeconds <= 120;
    } catch {
      return false;
    }
  },

  /**
   * Delete terminal
   */
  async deleteTerminal(id: string, businessId = DEFAULT_BUSINESS_ID): Promise<void> {
    const docRef = doc(db, 'businesses', businessId, 'terminals', id);
    await deleteDoc(docRef);
  },
};

export default terminalService;
