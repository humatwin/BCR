import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './styles.css';

const root = createRoot(document.getElementById('root')!);

// /overlay : tableau public pour OBS, sans connexion. Le reste exige la session administrateur.
const page =
  window.location.pathname === '/overlay'
    ? import('./pages/Overlay').then(({ Overlay }) => <Overlay />)
    : import('./App').then(({ App }) => <App />);

// Import différé : une configuration invalide affiche un message au lieu d'une page vide.
page
  .then((el) => root.render(<StrictMode>{el}</StrictMode>))
  .catch((e: unknown) => {
    root.render(
      <p style={{ padding: 24, fontFamily: 'system-ui' }}>
        Configuration du site invalide : {e instanceof Error ? e.message : 'erreur inconnue'}
      </p>,
    );
  });
