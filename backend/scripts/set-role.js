// npm run set-role -- <email> <manager|supervisor|technician>
// Gives a staff member a role. The account must have signed in to the app (or been
// created in Firebase Console -> Authentication) first. Use this once for the first
// manager; after that a manager can change roles too.
import { admin, fail } from './_admin.js';

const [email, role] = process.argv.slice(2);
const roles = ['manager', 'supervisor', 'technician'];
if (!email || !roles.includes(role)) fail(`Usage: npm run set-role -- <email> <${roles.join('|')}>`);

const { db, auth, FieldValue } = admin();
try {
  const user = await auth.getUserByEmail(email.trim());
  const ref = db.collection('users').doc(user.uid);
  const snap = await ref.get();
  if (snap.exists) {
    await ref.update({ role });
  } else {
    await ref.set({
      name: user.displayName ?? email.split('@')[0],
      email: user.email ?? null,
      phone: user.phoneNumber ?? '',
      role,
      createdAt: FieldValue.serverTimestamp(),
    });
  }
  console.log(`${email} (uid ${user.uid}) is now ${role}. They will see it in the app right away.`);
} catch (error) {
  fail(`set-role failed: ${error.message}`);
}
