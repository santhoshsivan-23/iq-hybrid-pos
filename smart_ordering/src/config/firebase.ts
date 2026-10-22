import { initializeApp, getApps, getApp, FirebaseApp } from 'firebase/app';
import { getAuth, Auth } from 'firebase/auth';
import {
  initializeFirestore,
  getFirestore,
  persistentLocalCache,
  persistentMultipleTabManager,
  Firestore
} from 'firebase/firestore';
import { getFunctions, Functions } from 'firebase/functions';
import { getStorage, FirebaseStorage } from 'firebase/storage';

const firebaseConfig = {
  apiKey: import.meta.env.VITE_FIREBASE_API_KEY || 'AIzaSyC9zHr7kfdkZj0FE5RltLH058pGTOLIxlg',
  authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN || 'iq-restaurant-pos.firebaseapp.com',
  projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID || 'iq-restaurant-pos',
  storageBucket: import.meta.env.VITE_FIREBASE_STORAGE_BUCKET || 'iq-restaurant-pos.firebasestorage.app',
  messagingSenderId: import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID || '643343184677',
  appId: import.meta.env.VITE_FIREBASE_APP_ID || '1:643343184677:web:smartordering',
};

// Singleton initialization
export const app: FirebaseApp = getApps().length === 0 ? initializeApp(firebaseConfig) : getApp();

export const auth: Auth = getAuth(app);

// Enable offline IndexedDB persistence with multi-tab manager
let firestoreDb: Firestore;
try {
  firestoreDb = initializeFirestore(app, {
    localCache: persistentLocalCache({
      tabManager: persistentMultipleTabManager(),
    }),
  });
} catch {
  firestoreDb = getFirestore(app);
}

export const db: Firestore = firestoreDb;
export const functions: Functions = getFunctions(app);
export const storage: FirebaseStorage = getStorage(app);

export const DEFAULT_BUSINESS_ID = import.meta.env.VITE_DEFAULT_BUSINESS_ID || '100';

export default {
  app,
  auth,
  db,
  functions,
  storage,
  DEFAULT_BUSINESS_ID,
};
