import { Page } from '../components/ui';

// Section réservée au Journal BCR mensuel (TASKS, groupe E). Son backend n'existe pas encore :
// rien n'est inventé ici, la section se branchera sur ses fonctions quand elles seront livrées.
export function Journal() {
  return (
    <Page title="Journal BCR" intro="Édition mensuelle, parution le 1er du mois à 19 h (heure de Montréal).">
      <div className="card stack">
        <h2>Bientôt</h2>
        <p>Cette section servira à relire et approuver chaque édition avant sa parution : couverture, classements du mois, mentions, moments forts, puis le compte à rebours et l’envoi des notifications.</p>
        <p className="muted small">Les fonctions du Journal sont en cours de planification. Elles dépendent du consentement à l’image (étape 17), pour qu’aucun joueur, mineur surtout, ne paraisse sans accord.</p>
      </div>
    </Page>
  );
}
