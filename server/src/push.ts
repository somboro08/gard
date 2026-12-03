/** Un message de notification (le texte est celui que voit l'utilisateur). */
export interface PushMessage {
  title: string;
  body: string;
  /** Données pour ouvrir le bon écran au toucher (valeurs obligatoirement des chaînes). */
  data?: Record<string, string>;
}

/** Envoi vers des appareils. Renvoie les jetons définitivement invalides (à supprimer). */
export interface PushSender {
  readonly enabled: boolean;
  send(tokens: string[], msg: PushMessage): Promise<string[]>;
}

/** Aucun fournisseur configuré : les notifications serveur sont simplement désactivées. */
export const noopPush: PushSender = {
  enabled: false,
  async send() {
    return [];
  },
};

/** Accepte le JSON du compte de service tel quel ou encodé en base64. */
export function parseServiceAccount(raw: string): Record<string, unknown> {
  const text = raw.trim().startsWith('{') ? raw : Buffer.from(raw, 'base64').toString('utf8');
  const json = JSON.parse(text) as Record<string, unknown>;
  if (typeof json.project_id !== 'string' || typeof json.private_key !== 'string' || typeof json.client_email !== 'string') {
    throw new Error('FIREBASE_SERVICE_ACCOUNT invalide (project_id, private_key, client_email requis).');
  }
  return json;
}

const DEAD = new Set(['messaging/registration-token-not-registered', 'messaging/invalid-registration-token']);

/** Firebase Cloud Messaging (HTTP v1) via firebase-admin. */
export async function createFirebasePush(rawServiceAccount: string): Promise<PushSender> {
  const { cert, initializeApp } = await import('firebase-admin/app');
  const { getMessaging } = await import('firebase-admin/messaging');
  const app = initializeApp({ credential: cert(parseServiceAccount(rawServiceAccount) as never) }, `garde-${Date.now()}`);
  const messaging = getMessaging(app);
  return {
    enabled: true,
    async send(tokens, msg) {
      const dead: string[] = [];
      for (let i = 0; i < tokens.length; i += 500) {
        const batch = tokens.slice(i, i + 500);
        const res = await messaging.sendEachForMulticast({
          tokens: batch,
          notification: { title: msg.title, body: msg.body },
          data: msg.data,
          android: { priority: 'high', notification: { channelId: 'garde_events' } },
        });
        res.responses.forEach((r, idx) => {
          if (!r.success && r.error && DEAD.has(r.error.code)) dead.push(batch[idx] as string);
        });
      }
      return dead;
    },
  };
}
