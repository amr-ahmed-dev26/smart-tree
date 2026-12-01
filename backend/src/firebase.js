import admin from 'firebase-admin';

// Firebase Admin: verifies nothing on its own, it is the server's key to Firestore.
// It bypasses the Security Rules (like a database admin), so it only runs here,
// never in the Flutter app.
export function initFirebase(firebaseConfig) {
  if (!admin.apps.length) {
    admin.initializeApp(
      firebaseConfig.emulator
        ? { projectId: firebaseConfig.projectId }
        : {
            projectId: firebaseConfig.projectId,
            credential: admin.credential.cert({
              projectId: firebaseConfig.projectId,
              clientEmail: firebaseConfig.clientEmail,
              privateKey: firebaseConfig.privateKey,
            }),
          },
    );
  }
  return {
    db: admin.firestore(),
    auth: admin.auth(),
    FieldValue: admin.firestore.FieldValue,
    Timestamp: admin.firestore.Timestamp,
  };
}
