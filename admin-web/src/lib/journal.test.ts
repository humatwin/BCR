import { describe, expect, it } from 'vitest';
import { announceText, cleanCaptions, coverCandidates, editable, formFrom, journalPatch, listLabel, stateOf, toggleHidden, type JournalEdition } from './journal';

const ed: JournalEdition = {
  id: 'e1', month: '2026-11-01', month_name: { fr: 'novembre 2026', en: 'November 2026' },
  state: 'draft', published: false, publish_at: '2026-12-02T00:00:00.000Z',
  title_fr: 'Le Journal BCR · novembre 2026', title_en: null, intro_fr: null, intro_en: null,
  cover: { player: null, player_name: null, clip: null, caption_fr: null, caption_en: null },
  hidden: ['ranking:canada:-:all:MS'], captions: { 'mention:first_win:1': { fr: 'Bravo' } },
  generated_at: '2026-12-01T00:00:00Z', revision: 3, updated_at: '2026-12-01T00:00:00Z',
  scheduled_at: null, withdrawn_at: null, counts: { mentions: 10, highlights: 0, matches: 1903 },
};

describe('état d’une édition', () => {
  it('brouillon', () => expect(stateOf(ed).label).toBe('Brouillon'));
  it('programmée', () => expect(stateOf({ state: 'scheduled', published: false }).label).toBe('Programmée'));
  it('parue', () => expect(stateOf({ state: 'scheduled', published: true })).toEqual({ label: 'Parue', tone: 'ok' }));
  it('retirée', () => expect(stateOf({ state: 'withdrawn', published: false }).tone).toBe('danger'));
  it('modifiable avant parution seulement', () => {
    expect(editable(ed)).toBe(true);
    expect(editable({ state: 'scheduled', published: false })).toBe(true);
    expect(editable({ state: 'scheduled', published: true })).toBe(false);
    expect(editable({ state: 'withdrawn', published: false })).toBe(false);
  });
});

describe('modifications envoyées', () => {
  it('rien de changé, rien d’envoyé', () => expect(journalPatch(ed, formFrom(ed))).toEqual({}));
  it('texte : espaces retirés, vide devient null', () => {
    const f = { ...formFrom(ed), title_en: '  November  ', intro_fr: '   ' };
    expect(journalPatch(ed, f)).toEqual({ title_en: 'November' });
  });
  it('couverture effacée', () => {
    const e = { ...ed, cover: { ...ed.cover, player: 'BCR-1' } };
    expect(journalPatch(e, { ...formFrom(e), cover_player: '' })).toEqual({ cover_player: null });
  });
  it('même heure, autre écriture : pas envoyée', () =>
    expect(journalPatch(ed, { ...formFrom(ed), publish_at: '2026-12-01T19:00:00-05:00' })).toEqual({}));
  it('heure changée', () =>
    expect(journalPatch(ed, { ...formFrom(ed), publish_at: '2026-12-03T00:00:00.000Z' })).toEqual({ publish_at: '2026-12-03T00:00:00.000Z' }));
  it('masqués : ordre indifférent', () => {
    const e = { ...ed, hidden: ['a', 'b'] };
    expect(journalPatch(e, { ...formFrom(e), hidden: ['b', 'a'] })).toEqual({});
    expect(journalPatch(e, { ...formFrom(e), hidden: toggleHidden(e.hidden, 'c') })).toEqual({ hidden: ['a', 'b', 'c'] });
  });
  it('légendes nettoyées', () => {
    const f = { ...formFrom(ed), captions: { 'mention:first_win:1': { fr: ' ' }, x: { fr: ' Oui ', en: '' } } };
    expect(journalPatch(ed, f)).toEqual({ captions: { x: { fr: 'Oui' } } });
  });
});

describe('outils', () => {
  it('bascule masqué', () => {
    expect(toggleHidden(['a'], 'a')).toEqual([]);
    expect(toggleHidden([], 'a')).toEqual(['a']);
  });
  it('légende anglaise gardée', () => expect(cleanCaptions({ k: { fr: 'a', en: ' b ' } })).toEqual({ k: { fr: 'a', en: 'b' } }));
  it('candidats de couverture sans doublon', () => {
    const p = { id_bcr: 'BCR-1', name: 'A' };
    const q = { id_bcr: 'BCR-2', name: 'B' };
    const c = coverCandidates({
      mentions: [{ id: 'm', type: 't', title: { fr: '' }, rank: 1, players: [p], value: 1, detail: { fr: '' } }],
      rankings: { elite: [{ id: 'r', board: 'MD', scope: 'canada', area: null, age: null, board_name: { fr: 'Double' }, place: null, total: 1,
        items: [{ rank: 1, name: 'A / B', id_bcr: 'BCR-1', players: [p, q], province: null, movement: 'same', previous_rank: 1 }] }], provinces: [], ages: [] },
    });
    expect(c.map((x) => x.id_bcr)).toEqual(['BCR-1', 'BCR-2']);
  });
  it('nom de liste', () => {
    expect(listLabel({ board_name: { fr: 'Simple masculin' }, place: null, age: 'U17', scope: 'canada' })).toBe('Simple masculin · Canada · U17');
    expect(listLabel({ board_name: { fr: 'Simple féminin' }, place: { fr: 'Québec' }, age: null, scope: 'province' })).toBe('Simple féminin · Québec');
  });
});

describe('notifications de parution', () => {
  const w = (v: string) => v.slice(0, 10);
  it('brouillon : rien', () => expect(announceText(ed, w)).toBeNull());
  it('programmée', () => expect(announceText({ ...ed, state: 'scheduled' }, w)).toContain('Tu es dans le Journal'));
  it('phase 1', () => expect(announceText({ ...ed, state: 'scheduled', published: true, announced: { featured_at: '2026-12-02T00:00:00Z', all_at: null } }, w))
    .toBe('Notifications : présents 2026-12-02, les autres comptes 15 minutes plus tard.'));
  it('terminé', () => expect(announceText({ ...ed, state: 'scheduled', published: true, announced: { featured_at: '2026-12-02T00:00:00Z', all_at: '2026-12-02T00:15:00Z' } }, w))
    .toBe('Notifications envoyées : présents 2026-12-02, tous 2026-12-02.'));
});
