import { buildApp } from './app.js';
import { loadConfig } from './config.js';
import { createDb } from './db.js';
import { startDueWatcher } from './due-watcher.js';
import { migrate } from './migrate.js';
import { createFirebasePush, noopPush, type PushSender } from './push.js';

const config = loadConfig();
const db = createDb(config.databaseUrl);
const applied = await migrate(db);
if (applied.length) console.log(`Migrations appliquées : ${applied.join(', ')}`);

let push: PushSender = noopPush;
if (config.firebaseServiceAccount) {
  try {
    push = await createFirebasePush(config.firebaseServiceAccount);
    console.log('Notifications push : activées.');
  } catch (e) {
    console.error('Notifications push désactivées (FIREBASE_SERVICE_ACCOUNT invalide) :', (e as Error).message);
  }
} else {
  console.log('Notifications push : désactivées (FIREBASE_SERVICE_ACCOUNT absent).');
}

const app = await buildApp({ config, db, logger: true, push });
const stopWatcher = startDueWatcher(db, app.notifier, app.log);

const stop = async () => {
  stopWatcher();
  await app.close();
  await db.end();
  process.exit(0);
};
process.on('SIGINT', stop);
process.on('SIGTERM', stop);

await app.listen({ port: config.port, host: config.host });
