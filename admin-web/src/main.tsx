import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './styles.css';

const root = createRoot(document.getElementById('root')!);

// Import différé : une configuration invalide affiche un message au lieu d'une page vide.
import('./App')
  .then(({ App }) =>
    root.render(
      <StrictMode>
        <App />
      </StrictMode>,
    ),
  )
  .catch((e: unknown) => {
    root.render(
      <p style={{ padding: 24, fontFamily: 'system-ui' }}>
        Configuration du site invalide : {e instanceof Error ? e.message : 'erreur inconnue'}
      </p>,
    );
  });
