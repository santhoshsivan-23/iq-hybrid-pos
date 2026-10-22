import {
  signInWithEmailAndPassword,
  createUserWithEmailAndPassword,
  signOut as fbSignOut,
  onAuthStateChanged as fbOnAuthStateChanged,
  User as FirebaseUser,
} from 'firebase/auth';
import {
  doc,
  getDoc,
  setDoc,
  collection,
  query,
  where,
  getDocs,
  limit as firestoreLimit,
  serverTimestamp,
} from 'firebase/firestore';
import { auth, db } from '@/config/firebase';
import { User, AdminSession, UserRole } from '@/types';

const STORAGE_KEY = 'pos_portal_session';

export const authService = {
  /**
   * Listen to Firebase Auth state
   */
  onAuthStateChanged(callback: (user: FirebaseUser | null) => void) {
    return fbOnAuthStateChanged(auth, callback);
  },

  /**
   * Sign in with username or email and password.
   * Business ID is automatically resolved from the user's account and never entered manually.
   */
  async login(identifier: string, password: string, fallbackBusinessId = '100'): Promise<AdminSession> {
    const cleanIdentifier = identifier.trim();
    let emailToUse = cleanIdentifier;
    let detectedBusinessId = fallbackBusinessId;

    // If identifier is a username rather than an email, look up the email in Firestore
    if (!cleanIdentifier.includes('@')) {
      try {
        const usersCol = collection(db, 'users');
        const userQuery = query(usersCol, where('username', '==', cleanIdentifier), firestoreLimit(1));
        const userSnap = await getDocs(userQuery);

        if (!userSnap.empty) {
          const userData = userSnap.docs[0].data();
          if (userData.email) emailToUse = userData.email;
          if (userData.business_id) detectedBusinessId = String(userData.business_id);
        } else {
          // Check pos_customers registration collection
          const custCol = collection(db, 'pos_customers');
          const custQuery = query(custCol, where('username', '==', cleanIdentifier), firestoreLimit(1));
          const custSnap = await getDocs(custQuery);

          if (!custSnap.empty) {
            const custData = custSnap.docs[0].data();
            if (custData.email) emailToUse = custData.email;
            if (custData.businessId) detectedBusinessId = String(custData.businessId);
          } else {
            // Default internal tenant email pattern if direct username was provisioned
            emailToUse = `${cleanIdentifier.toLowerCase()}@iqpos.com`;
          }
        }
      } catch (err) {
        console.warn('Username to email resolution fallback:', err);
        emailToUse = `${cleanIdentifier.toLowerCase()}@iqpos.com`;
      }
    }

    const cred = await signInWithEmailAndPassword(auth, emailToUse, password);
    const fbUser = cred.user;

    // Retrieve user profile and automatically resolve accurate Business ID
    const userProfile = await this.resolveUserProfile(fbUser, cleanIdentifier, detectedBusinessId);

    // Automatically synchronize business ID in local storage
    if (userProfile.business_id) {
      localStorage.setItem('smart_ordering_business_id', String(userProfile.business_id));
    }

    const token = await fbUser.getIdToken();
    const session: AdminSession = { token, user: userProfile };

    // Persist in localStorage for compatibility with portal hooks
    localStorage.setItem(STORAGE_KEY, JSON.stringify(session));

    return session;
  },

  /**
   * Resiliently resolve a user's profile and ensure their real business_id is retrieved
   */
  async resolveUserProfile(
    fbUser: FirebaseUser,
    identifier: string,
    fallbackBusinessId = '100'
  ): Promise<User> {
    const userDocRef = doc(db, 'users', fbUser.uid);
    const userDoc = await getDoc(userDocRef);

    // 1. Direct document exists in /users/{fbUser.uid}
    if (userDoc.exists()) {
      const data = userDoc.data();
      let bId = data.business_id;

      // If business_id is missing on doc, look up in pos_customers by email
      if (!bId && fbUser.email) {
        try {
          const custSnap = await getDocs(
            query(collection(db, 'pos_customers'), where('email', '==', fbUser.email), firestoreLimit(1))
          );
          if (!custSnap.empty) {
            bId = custSnap.docs[0].data().businessId || custSnap.docs[0].data().business_id;
          }
        } catch {
          // ignore
        }
      }

      return {
        id: fbUser.uid,
        ...data,
        business_id: String(bId || fallbackBusinessId),
      } as User;
    }

    // 2. Search users collection by email or username field
    if (fbUser.email) {
      try {
        const usersCol = collection(db, 'users');
        const qEmail = query(usersCol, where('email', '==', fbUser.email), firestoreLimit(1));
        const emailSnap = await getDocs(qEmail);
        if (!emailSnap.empty) {
          const matchedData = emailSnap.docs[0].data();
          const userObj: User = {
            id: fbUser.uid,
            ...matchedData,
            business_id: String(matchedData.business_id || fallbackBusinessId),
          } as User;
          await setDoc(userDocRef, userObj, { merge: true });
          return userObj;
        }
      } catch {
        // ignore
      }
    }

    // 3. Search pos_customers registration directory for licensed business ID
    let finalBusinessId = fallbackBusinessId;
    let companyName = 'IQ Restaurant POS';
    if (fbUser.email) {
      try {
        const custCol = collection(db, 'pos_customers');
        const qCust = query(custCol, where('email', '==', fbUser.email), firestoreLimit(1));
        const custSnap = await getDocs(qCust);
        if (!custSnap.empty) {
          const custData = custSnap.docs[0].data();
          finalBusinessId = custData.businessId || custData.business_id || finalBusinessId;
          companyName = custData.businessName || companyName;
        }
      } catch {
        // ignore
      }
    }

    // 4. Fallback profile creation with accurate business ID
    const tokenResult = await fbUser.getIdTokenResult();
    const role = (tokenResult.claims.role as UserRole) || (fbUser.email?.includes('admin') ? 'Admin' : 'Staff');
    const userProfile: User = {
      id: fbUser.uid,
      username: identifier.includes('@') ? identifier.split('@')[0] : identifier,
      email: fbUser.email || identifier,
      role: role,
      status: 'Active',
      business_id: String(finalBusinessId),
      company_name: companyName,
    };

    await setDoc(userDocRef, {
      ...userProfile,
      created_at: serverTimestamp(),
    }, { merge: true });

    return userProfile;
  },

  /**
   * Register a new user account (Admin or Staff)
   */
  async registerUser(email: string, password: string, username: string, role: UserRole, businessId = '100'): Promise<User> {
    const cred = await createUserWithEmailAndPassword(auth, email.trim(), password);
    const fbUser = cred.user;

    const newUser: User = {
      id: fbUser.uid,
      username: username || email.split('@')[0],
      email: fbUser.email || email,
      role: role || 'Staff',
      status: 'Active',
      business_id: businessId,
      created_at: serverTimestamp(),
    };

    await setDoc(doc(db, 'users', fbUser.uid), newUser);
    return newUser;
  },

  /**
   * Sign out current session
   */
  async logout(): Promise<void> {
    try {
      await fbSignOut(auth);
    } finally {
      localStorage.removeItem(STORAGE_KEY);
    }
  },

  /**
   * Read stored session from localStorage
   */
  getStoredSession(): AdminSession | null {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      return raw ? JSON.parse(raw) : null;
    } catch {
      return null;
    }
  },
};

export default authService;
