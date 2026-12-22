import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';

const auth = { resetPasswordForEmail: vi.fn(), verifyOtp: vi.fn(), updateUser: vi.fn(), signOut: vi.fn() };
vi.mock('../lib/supabase', () => ({ supabase: { auth } }));
const { Recover } = await import('./Recover');

const type = (label: RegExp, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } });
const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('mot de passe oublié', () => {
  const onDone = vi.fn();
  const onCancel = vi.fn();
  beforeEach(async () => {
    vi.resetAllMocks();
    for (const f of Object.values(auth)) f.mockResolvedValue({ error: null });
    render(<Recover email="admin@exemple.ca" onDone={onDone} onCancel={onCancel} />);
    click('Envoyer le code');
    await screen.findByLabelText(/Code reçu/);
  });
  afterEach(cleanup);

  it('envoie le code, le vérifie puis change le mot de passe', async () => {
    expect(auth.resetPasswordForEmail).toHaveBeenCalledWith('admin@exemple.ca');
    type(/Code reçu/, '1234 5678');
    type(/Nouveau mot de passe/, 'un-bon-secret');
    click('Enregistrer');
    await waitFor(() => expect(onDone).toHaveBeenCalledOnce());
    expect(auth.verifyOtp).toHaveBeenCalledWith({ email: 'admin@exemple.ca', token: '12345678', type: 'recovery' });
    expect(auth.updateUser).toHaveBeenCalledWith({ password: 'un-bon-secret' });
  });

  it('ne change rien si le code est refusé', async () => {
    auth.verifyOtp.mockResolvedValue({ error: { status: 403 } });
    type(/Code reçu/, '00000000');
    type(/Nouveau mot de passe/, 'un-bon-secret');
    click('Enregistrer');
    await screen.findByText(/Code refusé/);
    expect(auth.updateUser).not.toHaveBeenCalled();
    expect(onDone).not.toHaveBeenCalled();
  });

  it('ne rejoue pas le code après un mot de passe refusé, et ferme la session si on abandonne', async () => {
    auth.updateUser.mockResolvedValue({ error: { code: 'weak_password' } });
    type(/Code reçu/, '12345678');
    type(/Nouveau mot de passe/, 'motdepasse');
    click('Enregistrer');
    await screen.findByText(/trop faible/);
    await waitFor(() => expect((screen.getByRole('button', { name: 'Enregistrer' }) as HTMLButtonElement).disabled).toBe(false));
    click('Enregistrer');
    await waitFor(() => expect(auth.updateUser).toHaveBeenCalledTimes(2));
    expect(auth.verifyOtp).toHaveBeenCalledOnce();
    await waitFor(() => expect((screen.getByRole('button', { name: 'Annuler' }) as HTMLButtonElement).disabled).toBe(false));
    click('Annuler');
    await waitFor(() => expect(onCancel).toHaveBeenCalledOnce());
    expect(auth.signOut).toHaveBeenCalledOnce();
  });
});
