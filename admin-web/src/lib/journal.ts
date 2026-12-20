// Logique pure de l'éditeur du Journal BCR (migration 44) : types, état affiché et calcul des modifications.

export type Bilingual = { fr: string; en?: string };

export interface JournalEdition {
  id: string;
  month: string;
  month_name: { fr: string; en: string };
  state: 'draft' | 'scheduled' | 'withdrawn';
  published: boolean;
  publish_at: string;
  title_fr: string;
  title_en: string | null;
  intro_fr: string | null;
  intro_en: string | null;
  cover: { player: string | null; player_name: string | null; clip: string | null; caption_fr: string | null; caption_en: string | null };
  hidden: string[];
  captions: Record<string, Bilingual>;
  generated_at: string | null;
  revision: number;
  updated_at: string;
  scheduled_at: string | null;
  withdrawn_at: string | null;
  counts: { mentions: number; highlights: number; matches: number | null };
  announced?: { featured_at: string | null; all_at: string | null };
}

export interface JournalPerson { id_bcr: string; name: string }
export interface RankingItem { rank: number; name: string; id_bcr: string; players: JournalPerson[]; province: string | null; movement: string; previous_rank: number | null }
export interface RankingList { id: string; board: string; scope: string; area: string | null; age: string | null; board_name: Bilingual; place: Bilingual | null; total: number; items: RankingItem[] }
export interface Mention { id: string; type: string; title: Bilingual; rank: number; players: JournalPerson[]; value: number | null; detail: Bilingual; caption?: Bilingual }
export interface HighlightEntry { id: string; clip: Record<string, unknown> | null; caption?: Bilingual }
export interface JournalContent {
  month?: string;
  matches?: number;
  rankings?: { elite: RankingList[]; provinces: { area: string; place: Bilingual; lists: RankingList[] }[]; ages: { age: string; lists: RankingList[] }[] };
  mentions?: Mention[];
  highlights?: HighlightEntry[];
}

export type Tone = 'neutral' | 'ok' | 'warn' | 'danger';

export function stateOf(e: Pick<JournalEdition, 'state' | 'published'>): { label: string; tone: Tone } {
  if (e.state === 'withdrawn') return { label: 'Retirée', tone: 'danger' };
  if (e.state === 'scheduled') return e.published ? { label: 'Parue', tone: 'ok' } : { label: 'Programmée', tone: 'warn' };
  return { label: 'Brouillon', tone: 'neutral' };
}

// Une édition parue ou retirée ne se modifie plus (le serveur le refuse aussi).
export function editable(e: Pick<JournalEdition, 'state' | 'published'>): boolean {
  return e.state === 'draft' || (e.state === 'scheduled' && !e.published);
}

export function toggleHidden(hidden: string[], id: string): string[] {
  return hidden.includes(id) ? hidden.filter((h) => h !== id) : [...hidden, id];
}

// Retire les légendes vides et les espaces ; une légende sans français disparaît (le serveur l'exige).
export function cleanCaptions(c: Record<string, { fr?: string; en?: string }>): Record<string, Bilingual> {
  const out: Record<string, Bilingual> = {};
  for (const [id, v] of Object.entries(c)) {
    const fr = (v.fr ?? '').trim();
    const en = (v.en ?? '').trim();
    if (!fr) continue;
    out[id] = en ? { fr, en } : { fr };
  }
  return out;
}

export interface JournalForm {
  title_fr: string; title_en: string; intro_fr: string; intro_en: string;
  cover_player: string; cover_clip: string; cover_caption_fr: string; cover_caption_en: string;
  publish_at: string | null; // ISO
  hidden: string[];
  captions: Record<string, { fr?: string; en?: string }>;
}

export function formFrom(e: JournalEdition): JournalForm {
  return {
    title_fr: e.title_fr, title_en: e.title_en ?? '', intro_fr: e.intro_fr ?? '', intro_en: e.intro_en ?? '',
    cover_player: e.cover.player ?? '', cover_clip: e.cover.clip ?? '',
    cover_caption_fr: e.cover.caption_fr ?? '', cover_caption_en: e.cover.caption_en ?? '',
    publish_at: e.publish_at, hidden: [...e.hidden], captions: { ...e.captions },
  };
}

const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);
const sortedKeys = (o: Record<string, unknown>) => Object.fromEntries(Object.keys(o).sort().map((k) => [k, o[k]]));

// Seules les clés modifiées partent au serveur (bcr_admin_journal_save_v1 applique un correctif partiel).
export function journalPatch(e: JournalEdition, f: JournalForm): Record<string, unknown> {
  const patch: Record<string, unknown> = {};
  const text = (k: string, before: string | null, after: string) => {
    const v = after.trim() || null;
    if (v !== (before ?? null)) patch[k] = v;
  };
  text('title_fr', e.title_fr, f.title_fr);
  text('title_en', e.title_en, f.title_en);
  text('intro_fr', e.intro_fr, f.intro_fr);
  text('intro_en', e.intro_en, f.intro_en);
  text('cover_player', e.cover.player, f.cover_player);
  text('cover_clip', e.cover.clip, f.cover_clip);
  text('cover_caption_fr', e.cover.caption_fr, f.cover_caption_fr);
  text('cover_caption_en', e.cover.caption_en, f.cover_caption_en);
  if (f.publish_at && new Date(f.publish_at).getTime() !== new Date(e.publish_at).getTime()) patch.publish_at = f.publish_at;
  if (!same([...f.hidden].sort(), [...e.hidden].sort())) patch.hidden = f.hidden;
  const caps = cleanCaptions(f.captions);
  if (!same(sortedKeys(caps), sortedKeys(e.captions))) patch.captions = caps;
  return patch;
}

// Joueurs proposés pour la couverture : ceux des mentions puis des classements élite, sans doublon.
export function coverCandidates(c: JournalContent): JournalPerson[] {
  const seen = new Set<string>();
  const out: JournalPerson[] = [];
  const add = (p?: JournalPerson | null) => {
    if (p?.id_bcr && !seen.has(p.id_bcr)) { seen.add(p.id_bcr); out.push(p); }
  };
  c.mentions?.forEach((m) => m.players.forEach(add));
  c.rankings?.elite.forEach((l) => l.items.forEach((i) => i.players.forEach(add)));
  return out;
}

// Titre court d'une liste de classement : « Simple masculin · Québec · U17 ».
export function listLabel(l: Pick<RankingList, 'board_name' | 'place' | 'age' | 'scope'>): string {
  return [l.board_name?.fr, l.scope === 'province' ? l.place?.fr : 'Canada', l.age].filter(Boolean).join(' · ');
}

// État des notifications de parution (migration 45) : titulaires présents d'abord, puis tous les comptes.
export function announceText(e: Pick<JournalEdition, 'announced' | 'published' | 'state'>, when: (v: string) => string): string | null {
  const a = e.announced;
  if (a?.all_at) return `Notifications envoyées : présents ${when(a.featured_at ?? a.all_at)}, tous ${when(a.all_at)}.`;
  if (a?.featured_at) return `Notifications : présents ${when(a.featured_at)}, les autres comptes 15 minutes plus tard.`;
  if (e.state === 'scheduled') return 'Notifications à la parution : « Tu es dans le Journal » aux présents, puis à tous 15 minutes après.';
  return null;
}
