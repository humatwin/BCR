// Décide l'écran d'accès à partir de la session Supabase et de bcr_admin_session_v1. Fonction pure, testée.
export type GateState = 'signed_out' | 'onboarding' | 'not_admin' | 'enroll' | 'challenge' | 'ready' | 'suspended';

export interface GateInput {
  hasSession: boolean;
  sessionValid: boolean; // bcr_admin_session_v1 a répondu ok
  admin: boolean;
  onboarding: boolean; // compte sans inscription BCR (bcr_me_v1)
  active: boolean; // usage_admin() côté serveur
  currentLevel: string | null;
  nextLevel: string | null;
}

export function decideGate(i: GateInput): GateState {
  if (!i.hasSession) return 'signed_out';
  if (!i.sessionValid) return 'suspended';
  if (!i.admin) return i.onboarding ? 'onboarding' : 'not_admin';
  if (i.currentLevel === 'aal2' && i.active) return 'ready';
  // Un facteur vérifié existe : il reste à saisir le code. Sinon, il faut d'abord l'inscrire.
  if (i.nextLevel === 'aal2') return 'challenge';
  return 'enroll';
}
