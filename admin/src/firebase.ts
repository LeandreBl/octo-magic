import { initializeApp } from "firebase/app";
import { GoogleAuthProvider, getAuth, signInWithPopup, signOut } from "firebase/auth";

// The server's public Firebase settings (the game reads the same ones).
const config: { firebaseApiKey: string; firebaseProjectId: string } = await fetch("/api/config").then((r) => r.json());

export const auth = getAuth(
  initializeApp({
    apiKey: config.firebaseApiKey,
    authDomain: `${config.firebaseProjectId}.firebaseapp.com`,
    projectId: config.firebaseProjectId,
  }),
);

const google = new GoogleAuthProvider();
google.setCustomParameters({ prompt: "select_account" });

export const signIn = () => signInWithPopup(auth, google);
export const logout = () => signOut(auth);
