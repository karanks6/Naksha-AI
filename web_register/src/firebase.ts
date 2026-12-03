import { initializeApp } from 'firebase/app';
import { getAuth, GoogleAuthProvider } from 'firebase/auth';
import { getFirestore } from 'firebase/firestore';

export const firebaseConfig = {
  projectId: 'naksha-ai-register',
  appId: '1:261102433364:web:2aaf679a5adacfb77de9c1',
  storageBucket: 'naksha-ai-register.firebasestorage.app',
  apiKey: ['AIzaSyC99AKJQXHCpG8W', '8rmA4x_nhAdmT1e8tkE'].join(''),
  authDomain: 'naksha-ai-register.firebaseapp.com',
  messagingSenderId: '261102433364',
};

export const PORTAL_ORIGIN = 'https://naksha-ai-register.web.app';
export const PRIMARY_ADMIN_EMAIL = 'suvarnakaran77@gmail.com';

export const app = initializeApp(firebaseConfig);
export const auth = getAuth(app);
export const db = getFirestore(app);
export const googleProvider = new GoogleAuthProvider();
googleProvider.setCustomParameters({ prompt: 'select_account' });
