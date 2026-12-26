# Textes de référence de l’iPhone · FR et EN

[Retour au tableau des écrans](AUDIT.md) · BCR `5b7cb5a` · 26 décembre 2026

Les 921 clés de l’application et les 8 clés des widgets sont classées par famille. Chaque ligne restitue les deux ressources décodées, y compris les textes du guide, les anciennes entrées, les fonctions en attente et la version 2. Le symbole ◇ signale une mention de la plateforme Apple à réexaminer. Les formats `%@` et `%lld` désignent des valeurs à insérer.

La dernière colonne donne un emplacement Swift où la clé apparaît littéralement. Un tiret peut désigner une clé composée, une interpolation, un ancien texte ou une clé sans usage apparent. La présence d’une clé ne prouve pas qu’un contrôle est actif. Le [tableau des parcours](AUDIT.md) fait cette distinction. Les noms et contenus éditoriaux, les refus FR/EN du serveur et les textes des interfaces système varient à l’exécution. Ils ne sont pas copiés ici. Les noms de langues sont écrits directement dans [AppLanguage.swift](../../ios/BCR/Data/AppLanguage.swift) et le logo Apple du visuel de partage dans [ProfileShare.swift](../../ios/BCR/Screens/ProfileShare.swift#L352).

## Application · 921 clés

[Fichier français](../../ios/BCR/fr.lproj/Localizable.strings) · [Fichier anglais](../../ios/BCR/en.lproj/Localizable.strings)


### Libellés communs

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `alert` | Alerte | Alert | [ControlsPreview L20](../../ios/BCR/Preview/ControlsPreview.swift#L20) |
| `apply` | Appliquer | Apply | [ControlsPreview L32](../../ios/BCR/Preview/ControlsPreview.swift#L32) |
| `brand` | BCR | BCR | [RootView L346](../../ios/BCR/App/RootView.swift#L346) |
| `confirm` | Exemple d’alerte | Sample alert | [ControlsPreview L45](../../ios/BCR/Preview/ControlsPreview.swift#L45) |
| `demo` | Exemple | Sample | [ControlsPreview L19](../../ios/BCR/Preview/ControlsPreview.swift#L19) |
| `dismiss` | Fermer | Close | [ControlsPreview L46](../../ios/BCR/Preview/ControlsPreview.swift#L46) |
| `guide` | Guide de style | Style guide | [StyleGuide L40](../../ios/BCR/Preview/StyleGuide.swift#L40) |
| `local` | Simulation locale | Local simulation | [ControlsPreview L15](../../ios/BCR/Preview/ControlsPreview.swift#L15) |
| `ok` | OK | OK | [RankingsView L265](../../ios/BCR/Screens/RankingsView.swift#L265) |
| `palette` | Couleurs | Colours | [IdentityPreview L35](../../ios/BCR/Preview/IdentityPreview.swift#L35) |
| `reset` | Réinitialiser | Reset | [ControlsPreview L35](../../ios/BCR/Preview/ControlsPreview.swift#L35) |
| `retry` | Réessayer | Retry | [BCRContent L19](../../ios/BCR/Design/BCRContent.swift#L19) |
| `soon` | Bientôt | Soon | [Components L397](../../ios/BCR/Design/Components.swift#L397) |
| `type` | Typographie | Typography | [IdentityPreview L55](../../ios/BCR/Preview/IdentityPreview.swift#L55) |

### about

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `about.age` | Âge | Age | [PlayersView L1188](../../ios/BCR/Screens/PlayersView.swift#L1188) |
| `about.age.value %lld` | %lld ans | %lld years old | — |
| `about.choose` | Choisir | Choose | [WelcomeViews L988](../../ios/BCR/Screens/WelcomeViews.swift#L988) |
| `about.city` | Ville | City | [PlayersView L1192](../../ios/BCR/Screens/PlayersView.swift#L1192) |
| `about.city.hint` | Ex. : Sherbrooke | E.g. Sherbrooke | [WelcomeViews L947](../../ios/BCR/Screens/WelcomeViews.swift#L947) |
| `about.empty.own` | Ajoute ton âge, ta ville, depuis quand tu joues, ton idole et ton style de jeu dans Plus → Réglages → À propos. Tout le monde les verra ici. | Add your age, city, how long you've played, your idol and your playing style in More → Settings → About. Everyone will see them here. | [PlayersView L1211](../../ios/BCR/Screens/PlayersView.swift#L1211) |
| `about.idol` | Idole | Idol | [PlayersView L1197](../../ios/BCR/Screens/PlayersView.swift#L1197) |
| `about.idol.hint` | Ex. : Viktor Axelsen | E.g. Viktor Axelsen | [WelcomeViews L964](../../ios/BCR/Screens/WelcomeViews.swift#L964) |
| `about.invalid` | Vérifie tes réponses : 80 caractères au plus pour l'idole, 120 pour la ville et le style, sans les signes &lt; et &gt;. | Check your answers: at most 80 characters for the idol and 120 for the city and style, without &lt; or &gt;. | [AboutMe L142](../../ios/BCR/Data/AboutMe.swift#L142) |
| `about.lead` | Quelques réponses pour que les autres joueurs te connaissent. Tout est facultatif et modifiable plus tard dans Réglages. | A few answers so other players get to know you. Everything is optional and can be changed later in Settings. | [WelcomeViews L909](../../ios/BCR/Screens/WelcomeViews.swift#L909) |
| `about.none` | Ne pas indiquer | Prefer not to say | [WelcomeViews L938](../../ios/BCR/Screens/WelcomeViews.swift#L938) |
| `about.save` | Enregistrer | Save | [WelcomeViews L922](../../ios/BCR/Screens/WelcomeViews.swift#L922) |
| `about.section` | À propos | About | [MoreViews L379](../../ios/BCR/Screens/MoreViews.swift#L379) |
| `about.since` | Joue au badminton depuis | Playing badminton since | [PlayersView L1194](../../ios/BCR/Screens/PlayersView.swift#L1194) |
| `about.style` | Style de jeu | Playing style | [PlayersView L1199](../../ios/BCR/Screens/PlayersView.swift#L1199) |
| `about.style.hint` | Ex. : offensif, gros smash, jeu au filet | E.g. attacking, big smash, net play | [WelcomeViews L969](../../ios/BCR/Screens/WelcomeViews.swift#L969) |
| `about.title` | Présente-toi | Introduce yourself | [WelcomeViews L909](../../ios/BCR/Screens/WelcomeViews.swift#L909) |
| `about.visibility` | Visible par tous dans l'onglet Progression de ta fiche. Pour un compte de moins de 18 ans (19 dans certaines provinces), seul toi le vois. | Visible to everyone in the Progress tab of your profile. For accounts under 18 (19 in some provinces), only you can see it. | [WelcomeViews L972](../../ios/BCR/Screens/WelcomeViews.swift#L972) |

### action

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `action.cancel` | Annuler | Cancel | [AvatarCropView L87](../../ios/BCR/Screens/AvatarCropView.swift#L87) |

### alerts

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `alerts.account` | Connecte-toi pour le rappel d’essai. Associe ta fiche de joueur pour suivre ta progression. | Sign in for the trial reminder. Link your player profile to track your progress. | [AlertSettingsView L27](../../ios/BCR/Screens/AlertSettingsView.swift#L27) |
| `alerts.authorize` ◇ | Ouvrir les réglages d’iOS | Open iOS settings | [AlertSettingsView L13](../../ios/BCR/Screens/AlertSettingsView.swift#L13) |
| `alerts.bcr` | Actualités BCR | BCR news | [AlertSettingsView L45](../../ios/BCR/Screens/AlertSettingsView.swift#L45) |
| `alerts.blocked` | Les notifications de BCR sont désactivées sur cet appareil. | BCR notifications are off on this device. | [AlertSettingsView L16](../../ios/BCR/Screens/AlertSettingsView.swift#L16) |
| `alerts.board` | Discipline | Discipline | [AlertSettingsView L34](../../ios/BCR/Screens/AlertSettingsView.swift#L34) |
| `alerts.clip` | Un nouvel échange à voir 👀 | A new rally to watch 👀 | [PlayerAlerts L225](../../ios/BCR/Data/PlayerAlerts.swift#L225) |
| `alerts.clip.body` | Et toi, où aurais-tu placé le volant ? Regarde la vidéo. | Where would you have placed the shuttle? Watch the clip. | [PlayerAlerts L226](../../ios/BCR/Data/PlayerAlerts.swift#L226) |
| `alerts.free` | Ton analyse gratuite t’attend 🏸 | Your free analysis is waiting 🏸 | [PlayerAlerts L288](../../ios/BCR/Data/PlayerAlerts.swift#L288) |
| `alerts.frequency` ◇ | BCR vérifie les nouveautés à l’ouverture et quand iOS autorise une actualisation. Les alertes de nuit attendent 8 h (Montréal). | BCR checks for updates when you open the app and when iOS allows a refresh. Overnight alerts wait until 8 AM (Montréal). | [AlertSettingsView L47](../../ios/BCR/Screens/AlertSettingsView.swift#L47) |
| `alerts.headline` | À la une dans BCR | In the BCR headlines | [PlayerAlerts L238](../../ios/BCR/Data/PlayerAlerts.swift#L238) |
| `alerts.headline.body` | Une nouvelle publication vient de paraître. Découvre-la sur l’accueil. | There’s a new story for you on the home page. | [PlayerAlerts L239](../../ios/BCR/Data/PlayerAlerts.swift#L239) |
| `alerts.journal` | Le Journal BCR est paru | The BCR Journal is out | [PlayerAlerts L263](../../ios/BCR/Data/PlayerAlerts.swift#L263) |
| `alerts.journal.body %@` | L’édition de %@ est en ligne. Découvre-la dans l’app. | The %@ edition is online. Read it in the app. | — |
| `alerts.journal.you` | Tu es dans le Journal | You’re in the Journal | [PlayerAlerts L260](../../ios/BCR/Data/PlayerAlerts.swift#L260) |
| `alerts.journal.you.body %@` | Tu figures dans le Journal BCR de %@. Découvre-le avant tout le monde ! | You’re in the %@ BCR Journal. See it before everyone else! | — |
| `alerts.leader` | Changement de nº 1 au Canada | New BCR leader in Canada | [AlertSettingsView L32](../../ios/BCR/Screens/AlertSettingsView.swift#L32) |
| `alerts.newLeader` | Nouveau nº 1 BCR au Canada 🏆 | New BCR leader in Canada 🏆 | [PlayerAlerts L215](../../ios/BCR/Data/PlayerAlerts.swift#L215) |
| `alerts.news` | Annonces et journal | Announcements and journal | [AlertSettingsView L43](../../ios/BCR/Screens/AlertSettingsView.swift#L43) |
| `alerts.once` | Un seul rappel le lendemain à 18 h 30 (Montréal) si ton essai est disponible. | One reminder the next day at 6:30 PM (Montréal) if your trial is available. | [AlertSettingsView L28](../../ios/BCR/Screens/AlertSettingsView.swift#L28) |
| `alerts.progress` | Quand je gagne des places | When I move up | [AlertSettingsView L20](../../ios/BCR/Screens/AlertSettingsView.swift#L20) |
| `alerts.title` | Notifications | Notifications | [AlertSettingsView L60](../../ios/BCR/Screens/AlertSettingsView.swift#L60) |
| `alerts.trial` | Mon analyse vidéo gratuite | My free video analysis | [AlertSettingsView L22](../../ios/BCR/Screens/AlertSettingsView.swift#L22) |
| `alerts.trial.pair` | En attaque, comment votre duo couvre-t-il le terrain ? Revois votre placement avec une vidéo de double. | How do you and your partner cover the court on attack? Review your positioning with a doubles video. | [PlayerAlerts L287](../../ios/BCR/Data/PlayerAlerts.swift#L287) |
| `alerts.trial.solo` | Où passes-tu le plus de temps sur le terrain ? Choisis une vidéo pour découvrir ta carte de déplacements. | Where do you spend the most time on court? Pick a video to see your movement map. | [PlayerAlerts L287](../../ios/BCR/Data/PlayerAlerts.swift#L287) |
| `alerts.up` | Tu remontes au classement ! 🏸 | You’re moving up! 🏸 | [PlayerAlerts L182](../../ios/BCR/Data/PlayerAlerts.swift#L182) |
| `alerts.video` | Nouvelles vidéos courtes | New short videos | [AlertSettingsView L42](../../ios/BCR/Screens/AlertSettingsView.swift#L42) |
| `alerts.widgetTip` | Sur ton écran d’accueil, ajoute un widget BCR pour voir ta cote ou tes points de Badminton Canada. Le format moyen montre jusqu’à trois disciplines. | Add a BCR widget to your Home Screen to see your rating or Badminton Canada points. The medium size shows up to three disciplines. | [AlertSettingsView L51](../../ios/BCR/Screens/AlertSettingsView.swift#L51) |
| `alerts.widgets` | Widgets de classement | Ranking widgets | [AlertSettingsView L55](../../ios/BCR/Screens/AlertSettingsView.swift#L55) |
| `alerts.you` | Pour toi | For you | [AlertSettingsView L25](../../ios/BCR/Screens/AlertSettingsView.swift#L25) |

### analyst · version 2

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `analyst.account` | Reconnecte-toi avec le compte de cette analyse ou de cet achat. | Sign in again with the account used for this analysis or purchase. | [AnalystView L458](../../ios/BCR/Analyst/AnalystView.swift#L458) |
| `analyst.active` | BCR Premium est actif | BCR Premium is active | [AnalystView L192](../../ios/BCR/Analyst/AnalystView.swift#L192) |
| `analyst.addChange %@` | Changer de côté à %@ | Switch sides at %@ | — |
| `analyst.average` | Vitesse moyenne | Average speed | [AnalystReportView L176](../../ios/BCR/Analyst/AnalystReportView.swift#L176) |
| `analyst.back` | Tiers arrière | Back third | [AnalystReportView L162](../../ios/BCR/Analyst/AnalystReportView.swift#L162) |
| `analyst.balance %lld` | Analyses restantes · %lld sur 5 | %lld of 5 analyses left | — |
| `analyst.boxes` | Précision réduite · Le suivi des chevilles est indisponible. Les positions sont estimées à partir des silhouettes. | Reduced precision · Positions are estimated from player outlines because ankle tracking is unavailable. | — |
| `analyst.bursts` | Accélérations soutenues | Fast bursts | [AnalystReportView L182](../../ios/BCR/Analyst/AnalystReportView.swift#L182) |
| `analyst.cancel` | Annuler | Cancel | [AnalystView L75](../../ios/BCR/Analyst/AnalystView.swift#L75) |
| `analyst.changes` | Changements de côté | Changes of ends | [AnalystView L530](../../ios/BCR/Analyst/AnalystView.swift#L530) |
| `analyst.changes.info` | Place le curseur à chaque changement de côté et ajoute le moment. Touche un moment pour le retirer. | Move the slider to each change of ends and add the time. Tap a time to remove it. | [AnalystView L532](../../ios/BCR/Analyst/AnalystView.swift#L532) |
| `analyst.charge` | Un rapport très incomplet te sera signalé avant de décompter une analyse. La relecture reste gratuite. | We’ll flag a report with many missing results before using an analysis. Reopening a report is free. | [AnalystView L549](../../ios/BCR/Analyst/AnalystView.swift#L549) |
| `analyst.choose` | Choisir une vidéo | Choose a video | [AnalystView L196](../../ios/BCR/Analyst/AnalystView.swift#L196) |
| `analyst.coach` | Coachs / Parents | Coaches / Parents | [AnalystView L210](../../ios/BCR/Analyst/AnalystView.swift#L210) |
| `analyst.coach.info` | Pour analyser chaque rencontre, à ton rythme. | For reviewing every match, at your own pace. | [AnalystView L259](../../ios/BCR/Analyst/AnalystView.swift#L259) |
| `analyst.compare` | Comparer les côtés | Compare sides | [AnalystSummary L317](../../ios/BCR/Analyst/AnalystSummary.swift#L317) |
| `analyst.confirm` | Les points suivent les lignes extérieures | The corners match the outer lines | [AnalystView L547](../../ios/BCR/Analyst/AnalystView.swift#L547) |
| `analyst.corner %lld` | Coin %lld | Corner %lld | — |
| `analyst.corners` | Vérifie le terrain | Check the court | [AnalystView L487](../../ios/BCR/Analyst/AnalystView.swift#L487) |
| `analyst.corners.info` | Vérifie les quatre coins extérieurs du double, même en simple. Ajuste les points au besoin. Si un coin est coupé, place son point dans la marge autour de l’image. L’analyse des coups et des points est automatique. | Check all four outer doubles corners, even in singles. Adjust the dots if needed. If a corner is cut off, place its dot in the margin around the image. Shots and points are analyzed automatically. | [AnalystView L488](../../ios/BCR/Analyst/AnalystView.swift#L488) |
| `analyst.count %lld` | Frappes · %lld | Shots · %lld | — |
| `analyst.coverage` | Part de la vidéo suivie | Video tracked | — |
| `analyst.credits %lld` | Crédits disponibles · %lld | Available credits · %lld | — |
| `analyst.cue.back` | Plus de 40 % du temps suivi se passe au fond. Vérifie quand tu repars vers l’avant après une frappe du fond. | Over 40% of tracked time was in the back third. Review how early you start forward after a deep return. | [AnalystReportView L220](../../ios/BCR/Analyst/AnalystReportView.swift#L220) |
| `analyst.cue.depth` | Tes déplacements suivent surtout la longueur du terrain. Observe ton premier pas vers le filet après une frappe du fond. | You moved more along the length of the court. Review your first step toward the net after playing from the back. | [AnalystReportView L222](../../ios/BCR/Analyst/AnalystReportView.swift#L222) |
| `analyst.cue.lateral` | Tes déplacements sont surtout latéraux. Observe ton premier pas vers le centre après une sortie sur le côté. | You moved more sideways than forward and back. Watch your first step back toward center after a wide reach. | [AnalystReportView L222](../../ios/BCR/Analyst/AnalystReportView.swift#L222) |
| `analyst.cue.net` | Plus de 40 % du temps suivi se passe à l’avant. Observe ta réaction à un lob dans ton dos. | Over 40% of tracked time was near the net. Check how quickly you can cover a lift behind you. | [AnalystReportView L221](../../ios/BCR/Analyst/AnalystReportView.swift#L221) |
| `analyst.cue.parallel` | Votre duo joue surtout côte à côte. Regardez qui couvre le centre quand vous vous déplacez ensemble. | Your pair spent more time side by side. Review who covers the middle when you both move laterally. | [AnalystReportView L219](../../ios/BCR/Analyst/AnalystReportView.swift#L219) |
| `analyst.cue.stack` | Votre duo joue surtout en avant et en arrière. Vérifiez la rotation quand le joueur du fond avance. | Your pair spent more time front and back. Check how you rotate when the rear player moves forward. | [AnalystReportView L219](../../ios/BCR/Analyst/AnalystReportView.swift#L219) |
| `analyst.delete` | Supprimer le rapport | Delete report | [AnalystView L154](../../ios/BCR/Analyst/AnalystView.swift#L154) |
| `analyst.delete.confirm` | Supprimer le rapport et ses échanges? | Delete this report and its rally history? | [AnalystView L151](../../ios/BCR/Analyst/AnalystView.swift#L151) |
| `analyst.depth` | Avant et arrière | Forward and back | [AnalystReportView L179](../../ios/BCR/Analyst/AnalystReportView.swift#L179) |
| `analyst.description` | Découvre ton style de jeu, tes coups, tes déplacements et des exercices adaptés. Ta première analyse est gratuite. | Discover your playing style, shots, movement and tailored drills. Your first analysis is free. | [AnalystView L170](../../ios/BCR/Analyst/AnalystView.swift#L170) |
| `analyst.discipline` | Discipline | Discipline | [AnalystView L521](../../ios/BCR/Analyst/AnalystView.swift#L521) |
| `analyst.distance` | Distance parcourue | Distance covered | — |
| `analyst.doubles` | Double | Doubles | [AnalystReportView L122](../../ios/BCR/Analyst/AnalystReportView.swift#L122) |
| `analyst.down` | Descendre | Move down | [AnalystView L586](../../ios/BCR/Analyst/AnalystView.swift#L586) |
| `analyst.duration` | Échange moyen | Average rally | [AnalystReportView L265](../../ios/BCR/Analyst/AnalystReportView.swift#L265) |
| `analyst.ending` | Fin de l’échange | How it ended | — |
| `analyst.ending.fault` | Faute | Fault | — |
| `analyst.ending.forced` | Erreur provoquée | Forced error | — |
| `analyst.ending.unforced` | Faute directe | Unforced error | — |
| `analyst.ending.unknown` | Non précisée | Unspecified | — |
| `analyst.ending.winner` | Coup gagnant | Winning shot | — |
| `analyst.ends %@` | Renouvellement annulé. Ton accès prend fin le %@. | Renewal canceled. Your access ends on %@. | — |
| `analyst.estimate` | Déplacements | Movement | [AnalystSummary L93](../../ios/BCR/Analyst/AnalystSummary.swift#L93) |
| `analyst.exempt.detail` | Découvre ton style de jeu, tes coups, tes déplacements et des exercices adaptés. Ton compte a un accès illimité. | Discover your playing style, shots, movement and tailored drills. Your account has unlimited access. | [AnalystView L168](../../ios/BCR/Analyst/AnalystView.swift#L168) |
| `analyst.far` | Côté éloigné | Far side | [AnalystView L528](../../ios/BCR/Analyst/AnalystView.swift#L528) |
| `analyst.fast` | Temps à rythme rapide | Time at a faster pace | [AnalystReportView L181](../../ios/BCR/Analyst/AnalystReportView.swift#L181) |
| `analyst.fast.info` | Le rythme rapide dépend des vitesses observées de ce côté. Une accélération soutenue dure au moins une demi-seconde. | The faster group is learned from this side’s own speeds. A burst lasts at least half a second. | [AnalystReportView L183](../../ios/BCR/Analyst/AnalystReportView.swift#L183) |
| `analyst.film` | Filme depuis le fond du terrain, avec une caméra fixe. Les quatre coins et les pieds des joueurs doivent rester visibles. | Use a steady view from behind the baseline. Keep all four corners and players’ feet in view. | [AnalystView L198](../../ios/BCR/Analyst/AnalystView.swift#L198) |
| `analyst.first` | Première moitié de la vidéo | First half of video | [AnalystReportView L186](../../ios/BCR/Analyst/AnalystReportView.swift#L186) |
| `analyst.footwork` | Jeu de jambes | Footwork | [AnalystReportView L196](../../ios/BCR/Analyst/AnalystReportView.swift#L196) |
| `analyst.foreground` | Garde cet écran ouvert pendant l’analyse. | Keep this screen open while the video is analyzed. | [AnalystView L74](../../ios/BCR/Analyst/AnalystView.swift#L74) |
| `analyst.formation` | Formation en double | Doubles formation | [AnalystReportView L191](../../ios/BCR/Analyst/AnalystReportView.swift#L191) |
| `analyst.free` | 1 analyse gratuite disponible | 1 free analysis available | [AnalystView L193](../../ios/BCR/Analyst/AnalystView.swift#L193) |
| `analyst.front` | Tiers avant | Front third | [AnalystReportView L162](../../ios/BCR/Analyst/AnalystReportView.swift#L162) |
| `analyst.guest.detail` | Connecte-toi ou crée un compte pour analyser tes coups et tes déplacements à partir de ta vidéo de match. Aucun abonnement requis. | Sign in or create an account to analyze your shots and court coverage from your match video. No subscription required. | [AnalystView L167](../../ios/BCR/Analyst/AnalystView.swift#L167) |
| `analyst.guest.headline` | Ta première analyse gratuite | Your first free analysis | [AnalystView L164](../../ios/BCR/Analyst/AnalystView.swift#L164) |
| `analyst.headline` | Tes échanges | Your rallies | [AnalystView L164](../../ios/BCR/Analyst/AnalystView.swift#L164) |
| `analyst.heat` | Occupation du terrain | Court coverage | [AnalystReportView L139](../../ios/BCR/Analyst/AnalystReportView.swift#L139) |
| `analyst.heat.detail` | Part du temps passé dans chaque zone, face au filet. En double, les deux partenaires sont comptés. | Share of time spent in each zone, facing the net. In doubles, both partners are counted. | [AnalystReportView L140](../../ios/BCR/Analyst/AnalystReportView.swift#L140) |
| `analyst.history` | Sur cet appareil | Saved on this device | [AnalystView L322](../../ios/BCR/Analyst/AnalystView.swift#L322) |
| `analyst.inPlay` | Temps de jeu annoté | Tagged playing time | [AnalystReportView L268](../../ios/BCR/Analyst/AnalystReportView.swift#L268) |
| `analyst.insufficient` | Suivi insuffisant. Vérifie les coins, le côté et le nombre de joueurs. Aucun crédit utilisé. | Too little movement could be tracked. Check the court, side and number of players. No credit used. | [AnalystView L462](../../ios/BCR/Analyst/AnalystView.swift#L462) |
| `analyst.invalid` | Garde les points dans le sens horaire à partir du coin éloigné à gauche. | Keep the four markers in clockwise order from the far left corner. | [AnalystView L545](../../ios/BCR/Analyst/AnalystView.swift#L545) |
| `analyst.lastShot` | Dernière frappe | Last shot | — |
| `analyst.lateral` | Déplacement latéral | Side to side | [AnalystReportView L178](../../ios/BCR/Analyst/AnalystReportView.swift#L178) |
| `analyst.left` | Déplacer vers la gauche | Move left | [AnalystView L583](../../ios/BCR/Analyst/AnalystView.swift#L583) |
| `analyst.leftShare` | Tiers gauche | Left third | [AnalystReportView L167](../../ios/BCR/Analyst/AnalystReportView.swift#L167) |
| `analyst.limitations` | La qualité de l’analyse dépend de la qualité de la vidéo. Pour un meilleur résultat, filme depuis l’arrière du terrain avec une caméra fixe, le terrain entier visible, un bon éclairage et les joueurs visibles de la tête aux pieds. | Analysis quality depends on video quality. For the best result, film from behind the court with a fixed camera, the whole court in view, good lighting and players visible from head to toe. | [AnalystReportView L73](../../ios/BCR/Analyst/AnalystReportView.swift#L73) |
| `analyst.long` | 9 frappes et plus | 9+ shots | [AnalystReportView L264](../../ios/BCR/Analyst/AnalystReportView.swift#L264) |
| `analyst.longest` | Échange le plus long | Longest rally | [AnalystReportView L266](../../ios/BCR/Analyst/AnalystReportView.swift#L266) |
| `analyst.lost` | Perdu | Lost | [AnalystReportView L280](../../ios/BCR/Analyst/AnalystReportView.swift#L280) |
| `analyst.manage` | Gérer l’abonnement | Manage subscription | [AnalystView L249](../../ios/BCR/Analyst/AnalystView.swift#L249) |
| `analyst.median` | Temps de retour médian | Median return time | [AnalystReportView L201](../../ios/BCR/Analyst/AnalystReportView.swift#L201) |
| `analyst.medium` | 5 à 8 frappes | 5–8 shots | [AnalystReportView L263](../../ios/BCR/Analyst/AnalystReportView.swift#L263) |
| `analyst.middle` | Tiers central | Middle third | [AnalystReportView L162](../../ios/BCR/Analyst/AnalystReportView.swift#L162) |
| `analyst.monthly` | BCR Mensuel | BCR Monthly | [AnalystView L210](../../ios/BCR/Analyst/AnalystView.swift#L210) |
| `analyst.monthly.info` | Pour suivre ton jeu d’un match à l’autre. | For tracking your game from one match to the next. | [AnalystView L258](../../ios/BCR/Analyst/AnalystView.swift#L258) |
| `analyst.mySide` | Mon côté | My side | [AnalystSummary L84](../../ios/BCR/Analyst/AnalystSummary.swift#L84) |
| `analyst.near` | Près de la caméra | Near camera | [AnalystView L527](../../ios/BCR/Analyst/AnalystView.swift#L527) |
| `analyst.net` | FILET | NET | [AnalystReportView L142](../../ios/BCR/Analyst/AnalystReportView.swift#L142) |
| `analyst.netVisits` | Entrées devant la ligne de service court | Entries inside short service line | [AnalystReportView L197](../../ios/BCR/Analyst/AnalystReportView.swift#L197) |
| `analyst.noShots` | Nombre de frappes · facultatif | Shot count · optional | — |
| `analyst.observed` | Temps suivi | Tracked time | — |
| `analyst.otherSide` | Autre côté | Other side | [AnalystSummary L84](../../ios/BCR/Analyst/AnalystSummary.swift#L84) |
| `analyst.outcome.fault` | Mes fautes | My faults | — |
| `analyst.outcome.forced` | Mes erreurs provoquées | My forced errors | — |
| `analyst.outcome.unforced` | Mes fautes directes | My unforced errors | — |
| `analyst.outcome.winner` | Mes coups gagnants | My winners | — |
| `analyst.overlap` | Choisis une fin après le début, sans chevaucher un autre échange. | Choose an end after the start and outside other rallies. | — |
| `analyst.pace` | Déplacements et rythme | Movement &amp; pace | [AnalystReportView L174](../../ios/BCR/Analyst/AnalystReportView.swift#L174) |
| `analyst.paid.detail` | Découvre ton style de jeu, tes coups, tes déplacements et des exercices adaptés. | Discover your playing style, shots, movement and tailored drills. | [AnalystView L169](../../ios/BCR/Analyst/AnalystView.swift#L169) |
| `analyst.parallel` | Côte à côte | Side by side | [AnalystReportView L193](../../ios/BCR/Analyst/AnalystReportView.swift#L193) |
| `analyst.partial` | Suivi partiel. Ces chiffres couvrent uniquement les séquences visibles. | Partial tracking. These numbers cover only the visible sections. | — |
| `analyst.peak` | Seconde la plus rapide | Fastest one-second stretch | [AnalystReportView L177](../../ios/BCR/Analyst/AnalystReportView.swift#L177) |
| `analyst.pending` | Ton achat est en attente d’approbation. | Your purchase is waiting for approval. | [AnalystView L465](../../ios/BCR/Analyst/AnalystView.swift#L465) |
| `analyst.period` | Le solde revient à 5 à chaque renouvellement. | Your balance resets to 5 at each renewal. | [AnalystView L219](../../ios/BCR/Analyst/AnalystView.swift#L219) |
| `analyst.permonth %@` | %@ par mois | %@ per month | — |
| `analyst.plans` | Plus d’analyses | More analyses | — |
| `analyst.point` | Point | Point | — |
| `analyst.points` | Points gagnés | Points won | [AnalystReportView L259](../../ios/BCR/Analyst/AnalystReportView.swift#L259) |
| `analyst.policy` | Confidentialité | Privacy policy | [AnalystView L317](../../ios/BCR/Analyst/AnalystView.swift#L317) |
| `analyst.premium.included` | Tes analyses sont illimitées. Tu conserves tes crédits et tout essai inutilisé. | Enjoy unlimited analyses. You keep your credits and any unused trial. | [AnalystView L214](../../ios/BCR/Analyst/AnalystView.swift#L214) |
| `analyst.premium.unavailable` ◇ | L’App Store ne propose pas ces achats pour le moment. Réessaie plus tard. | The App Store is not offering these purchases right now. Please try again later. | [AnalystView L244](../../ios/BCR/Analyst/AnalystView.swift#L244) |
| `analyst.preview.adjust` | Ajuster le terrain | Adjust the court | [AnalystView L431](../../ios/BCR/Analyst/AnalystView.swift#L431) |
| `analyst.preview.detail` | Une partie du match n’est pas assez visible pour une analyse complète. Ajuste le terrain et relance le calcul, ou annule sans frais. Aucune analyse n’est utilisée tant que tu n’ouvres pas le rapport. | Part of the match is not visible enough for a complete analysis. Adjust the court and run it again, or cancel at no cost. No analysis is used until you open the report. | [AnalystView L420](../../ios/BCR/Analyst/AnalystView.swift#L420) |
| `analyst.preview.ends %lld %lld` | Fins identifiées · %lld sur %lld | Endings identified · %lld of %lld | — |
| `analyst.preview.found %lld` | Échanges détectés · %lld | Rallies detected · %lld | — |
| `analyst.preview.open` | Utiliser une analyse et ouvrir | Use one analysis and open | [AnalystView L421](../../ios/BCR/Analyst/AnalystView.swift#L421) |
| `analyst.preview.points %lld %lld` | Points attribués · %lld sur %lld | Winners estimated · %lld of %lld | — |
| `analyst.preview.title` | Vidéo difficile à analyser | Video hard to analyze | [AnalystView L417](../../ios/BCR/Analyst/AnalystView.swift#L417) |
| `analyst.price %@` | Acheter pour %@ | Buy for %@ | — |
| `analyst.price.month %@` | S’abonner pour %@ par mois | Subscribe for %@ per month | — |
| `analyst.privacy` | La vidéo reste sur cet appareil. Tes rapports sont réservés à ton compte sur cet appareil. Utilise une vidéo que tu as le droit d’analyser. | Video stays on this device. Reports are private to this account on this device. Use footage you have permission to analyze. | [AnalystView L114](../../ios/BCR/Analyst/AnalystView.swift#L114) |
| `analyst.reach` | Écart maximal du centre | Farthest from center | [AnalystReportView L199](../../ios/BCR/Analyst/AnalystReportView.swift#L199) |
| `analyst.rearVisits` | Entrées dans les 2,2 m du fond | Entries into back 2.2 m | [AnalystReportView L198](../../ios/BCR/Analyst/AnalystReportView.swift#L198) |
| `analyst.recap` | Vue d’ensemble | Match overview | [AnalystSummary L79](../../ios/BCR/Analyst/AnalystSummary.swift#L79) |
| `analyst.recap.average` | Vitesse moy. | Avg. speed | [AnalystSummary L110](../../ios/BCR/Analyst/AnalystSummary.swift#L110) |
| `analyst.recap.coverage %@` | Suivi sur %@ | Tracked for %@ | — |
| `analyst.recap.distance` | Distance | Distance | [AnalystReportView L175](../../ios/BCR/Analyst/AnalystReportView.swift#L175) |
| `analyst.recap.faults` | Fautes | Errors | — |
| `analyst.recap.peak` | Vitesse max. | Top speed | [AnalystSummary L112](../../ios/BCR/Analyst/AnalystSummary.swift#L112) |
| `analyst.recap.perRally` | Frappes par échange | Shots per rally | [AnalystSummary L102](../../ios/BCR/Analyst/AnalystSummary.swift#L102) |
| `analyst.recap.rallies %lld` | Échanges · %lld | Rallies · %lld | — |
| `analyst.recap.ralliesCount` | Échanges | Rallies | [AnalystSummary L100](../../ios/BCR/Analyst/AnalystSummary.swift#L100) |
| `analyst.recap.score` | Points gagnés | Points won | — |
| `analyst.recap.shots` | Frappes | Strokes | [AnalystSummary L101](../../ios/BCR/Analyst/AnalystSummary.swift#L101) |
| `analyst.recap.team` | Dist. équipe | Team distance | [AnalystReportView L175](../../ios/BCR/Analyst/AnalystReportView.swift#L175) |
| `analyst.recap.unknown %lld` | Points non attribués · %lld | Unassigned points · %lld | — |
| `analyst.recap.winners` | Gagnants | Winners | — |
| `analyst.receiving` | Au retour | On return | [AnalystReportView L261](../../ios/BCR/Analyst/AnalystReportView.swift#L261) |
| `analyst.recover` | Terminer l’enregistrement | Finish saving my report | [AnalystView L187](../../ios/BCR/Analyst/AnalystView.swift#L187) |
| `analyst.removeTag` | Retirer l’annotation | Remove rally tag | [AnalystReportView L286](../../ios/BCR/Analyst/AnalystReportView.swift#L286) |
| `analyst.renewal` ◇ | Apple facture ton compte chaque mois. Tu peux annuler dans tes abonnements App Store au moins 24 heures avant le renouvellement. | Apple charges your account monthly. You can cancel in your App Store subscriptions at least 24 hours before renewal. | [AnalystView L234](../../ios/BCR/Analyst/AnalystView.swift#L234) |
| `analyst.replay.ahead` | Avancer de 5 secondes | Skip ahead 5 seconds | [AnalystReplay L135](../../ios/BCR/Analyst/AnalystReplay.swift#L135) |
| `analyst.replay.back` | Reculer de 5 secondes | Go back 5 seconds | [AnalystReplay L135](../../ios/BCR/Analyst/AnalystReplay.swift#L135) |
| `analyst.replay.choose` | Revoir avec la vidéo d’origine | Replay with original video | [AnalystReplay L238](../../ios/BCR/Analyst/AnalystReplay.swift#L238) |
| `analyst.replay.collapse` | Quitter le plein écran | Exit full screen | [AnalystReplay L143](../../ios/BCR/Analyst/AnalystReplay.swift#L143) |
| `analyst.replay.expand` | Plein écran | Full screen | [AnalystReplay L143](../../ios/BCR/Analyst/AnalystReplay.swift#L143) |
| `analyst.replay.failed` | Lecture impossible. Rouvre la vidéo depuis Photos. | The video can’t play. Open it again from Photos. | [AnalystReplay L60](../../ios/BCR/Analyst/AnalystReplay.swift#L60) |
| `analyst.replay.hint` | Choisis la même vidéo dans Photos. La relecture est gratuite. | Select the same video in Photos. Replays are free. | [AnalystReplay L243](../../ios/BCR/Analyst/AnalystReplay.swift#L243) |
| `analyst.replay.mismatch` | Vidéo illisible ou durée différente. Choisis la vidéo d’origine. | The clip could not be read or its duration differs. Select the original video. | [AnalystReplay L243](../../ios/BCR/Analyst/AnalystReplay.swift#L243) |
| `analyst.replay.mute` | Couper le son | Mute | [AnalystReplay L200](../../ios/BCR/Analyst/AnalystReplay.swift#L200) |
| `analyst.replay.pause` | Mettre en pause | Pause video | [AnalystReplay L123](../../ios/BCR/Analyst/AnalystReplay.swift#L123) |
| `analyst.replay.play` | Lire la vidéo | Play video | [AnalystReplay L124](../../ios/BCR/Analyst/AnalystReplay.swift#L124) |
| `analyst.replay.restart` | Revoir la vidéo | Replay video | [AnalystReplay L124](../../ios/BCR/Analyst/AnalystReplay.swift#L124) |
| `analyst.replay.speed` | Vitesse de lecture | Playback speed | [AnalystReplay L202](../../ios/BCR/Analyst/AnalystReplay.swift#L202) |
| `analyst.replay.title` | Revois ton match avec le suivi du volant | Rewatch your match with shuttle tracking | [AnalystReplay L235](../../ios/BCR/Analyst/AnalystReplay.swift#L235) |
| `analyst.replay.trail` | Trajectoire | Shuttle trail | [AnalystReportView L117](../../ios/BCR/Analyst/AnalystReportView.swift#L117) |
| `analyst.replay.unmute` | Activer le son | Unmute | [AnalystReplay L200](../../ios/BCR/Analyst/AnalystReplay.swift#L200) |
| `analyst.report` | Analyse du match | Match analysis | [AnalystReportView L82](../../ios/BCR/Analyst/AnalystReportView.swift#L82) |
| `analyst.restore` | Restaurer les achats | Restore purchases | [AnalystView L252](../../ios/BCR/Analyst/AnalystView.swift#L252) |
| `analyst.retry` | Réessayer | Try again | [AnalystView L203](../../ios/BCR/Analyst/AnalystView.swift#L203) |
| `analyst.return.info` | Un retour commence à au moins 2 m du centre de ton demi-terrain et se termine à moins de 1 m. | A return starts at least 2 m from the middle of your half and ends within 1 m of it. | [AnalystReportView L202](../../ios/BCR/Analyst/AnalystReportView.swift#L202) |
| `analyst.returns` | Retours au centre | Returns to center | [AnalystReportView L200](../../ios/BCR/Analyst/AnalystReportView.swift#L200) |
| `analyst.review` | Moments à revoir | Moments to review | [AnalystReportView L210](../../ios/BCR/Analyst/AnalystReportView.swift#L210) |
| `analyst.right` | Déplacer vers la droite | Move right | [AnalystView L584](../../ios/BCR/Analyst/AnalystView.swift#L584) |
| `analyst.rightShare` | Tiers droit | Right third | [AnalystReportView L168](../../ios/BCR/Analyst/AnalystReportView.swift#L168) |
| `analyst.running` | Suivi des joueurs et du volant… | Tracking players and shuttle… | [AnalystView L71](../../ios/BCR/Analyst/AnalystView.swift#L71) |
| `analyst.sample` | Voir un exemple | See a sample report | [AnalystView L96](../../ios/BCR/Analyst/AnalystView.swift#L96) |
| `analyst.sample.detail` | Shi Yuqi – Lin Hangyang · 68 échanges · Gratuit | Shi Yuqi – Lin Hangyang · 68 rallies · Free | [AnalystView L97](../../ios/BCR/Analyst/AnalystView.swift#L97) |
| `analyst.sample.note` | Mon côté suit Shi Yuqi. Sélectionne Autre côté pour voir le profil et les exercices de Lin Hangyang. | My side follows Shi Yuqi. Select Other side to see Lin Hangyang’s profile and drills. | [AnalystReportView L44](../../ios/BCR/Analyst/AnalystReportView.swift#L44) |
| `analyst.save` | Enregistrer l’échange | Save rally | — |
| `analyst.saveError` | Impossible d’enregistrer les changements. | Couldn’t save changes to this report. | [AnalystReportView L101](../../ios/BCR/Analyst/AnalystReportView.swift#L101) |
| `analyst.saving` | Enregistrement du rapport… | Saving your report… | [AnalystView L71](../../ios/BCR/Analyst/AnalystView.swift#L71) |
| `analyst.second` | Deuxième moitié de la vidéo | Second half of video | [AnalystReportView L187](../../ios/BCR/Analyst/AnalystReportView.swift#L187) |
| `analyst.seek` | Position dans la vidéo | Video position | [AnalystReplay L162](../../ios/BCR/Analyst/AnalystReplay.swift#L162) |
| `analyst.server` | Mon côté | My side | — |
| `analyst.serving` | Au service | On serve | [AnalystReportView L260](../../ios/BCR/Analyst/AnalystReportView.swift#L260) |
| `analyst.short` | 1 à 4 frappes | 1–4 shots | [AnalystReportView L262](../../ios/BCR/Analyst/AnalystReportView.swift#L262) |
| `analyst.shot.block` | Bloc | Block | — |
| `analyst.shot.clear` | Dégagé | Clear | — |
| `analyst.shot.drive` | Drive ou poussée | Drive or push | — |
| `analyst.shot.drop` | Amorti | Drop | — |
| `analyst.shot.lift` | Lob | Lift | — |
| `analyst.shot.net` | Jeu au filet | Net shot | — |
| `analyst.shot.serve` | Service | Serve | — |
| `analyst.shot.smash` | Smash ou attaque au filet | Smash or kill | — |
| `analyst.shot.unknown` | Frappe | Shot | — |
| `analyst.shots` | Frappes en moyenne | Average shots recorded | [AnalystReportView L267](../../ios/BCR/Analyst/AnalystReportView.swift#L267) |
| `analyst.shuttle.count %lld` | %lld frappes | %lld shots | — |
| `analyst.shuttle.doubles` | Le modèle a appris à partir de simples. En double, les résultats sont expérimentaux et regroupés par équipe. | Shot recognition was trained on singles. In doubles, results are experimental and grouped by team. | — |
| `analyst.shuttle.errors` | Fautes · Filet ou sortie | Errors · Net or out | — |
| `analyst.shuttle.explain` | Le côté qui sert ensuite a gagné le point précédent. Quand ce service est bien visible, il aide à vérifier le résultat. Si la fin reste incertaine, aucun coup gagnant ni aucune faute n’est compté. Le suivi peut manquer un échange. Le score BCR reste inchangé. | The side serving next won the previous point. A clearly detected serve helps verify the result. If the ending is unclear, no winner or fault is counted. Tracking can miss a rally. Your BCR score stays unchanged. | — |
| `analyst.shuttle.finish.net` | Volant dans le filet | Into the net | — |
| `analyst.shuttle.finish.out` | Volant dehors | Shot out | — |
| `analyst.shuttle.finish.unknown` | Fin incertaine | Unclear ending | — |
| `analyst.shuttle.finish.winner` | Coup gagnant | Winner | — |
| `analyst.shuttle.help` | Déplie un échange pour voir les coups des deux côtés et revoir chaque frappe dans la vidéo. | Expand a rally to see both sides’ shots and replay each one in the video. | [RallySummary L81](../../ios/BCR/Analyst/RallySummary.swift#L81) |
| `analyst.shuttle.lost` | Trop peu de frappes visibles. Essaie un échange bien éclairé et stable avec tout le terrain visible. Aucun crédit utilisé. | Too few clear shuttle contacts. Try a steady, well-lit rally with the whole court in view. No credit used. | [AnalystView L461](../../ios/BCR/Analyst/AnalystView.swift#L461) |
| `analyst.shuttle.mix` | Répartition des coups | Shot breakdown | [RallySummary L66](../../ios/BCR/Analyst/RallySummary.swift#L66) |
| `analyst.shuttle.more` | Voir plus de séquences | Show more sequences | [RallySummary L112](../../ios/BCR/Analyst/RallySummary.swift#L112) |
| `analyst.shuttle.nextMine` | Mon côté sert ensuite | My side serves next | — |
| `analyst.shuttle.nextOther` | L’autre côté sert ensuite | The other side serves next | — |
| `analyst.shuttle.none` | Aucun coup attribué à ce côté. | No shots attributed to this side. | [RallySummary L77](../../ios/BCR/Analyst/RallySummary.swift#L77) |
| `analyst.shuttle.replay` | Revoir la fin | Replay ending | [RallySummary L100](../../ios/BCR/Analyst/RallySummary.swift#L100) |
| `analyst.shuttle.replayServe` | Revoir le service suivant | Replay the next serve | — |
| `analyst.shuttle.timeline` | Fil des échanges | Rally timeline | [RallySummary L80](../../ios/BCR/Analyst/RallySummary.swift#L80) |
| `analyst.shuttle.title` | Résumé du match | Match summary | [AnalystSummary L93](../../ios/BCR/Analyst/AnalystSummary.swift#L93) |
| `analyst.shuttle.trail` | Afficher la trajectoire | Show shuttle trail | [AnalystReportView L119](../../ios/BCR/Analyst/AnalystReportView.swift#L119) |
| `analyst.shuttle.unknown` | Fins incertaines | Undecided endings | — |
| `analyst.shuttle.visibility` | Images avec volant détecté | Frames with shuttle detected | — |
| `analyst.shuttle.winners` | Coups gagnants | Winners | — |
| `analyst.side` | Mon côté au début | My starting side | [AnalystView L525](../../ios/BCR/Analyst/AnalystView.swift#L525) |
| `analyst.single` | À l’unité | Pay as you go | [AnalystView L108](../../ios/BCR/Analyst/AnalystView.swift#L108) |
| `analyst.single.info` | Pour revoir un match en détail, sans abonnement. | For one match, with no subscription. | [AnalystView L108](../../ios/BCR/Analyst/AnalystView.swift#L108) |
| `analyst.singles` | Simple | Singles | [AnalystReportView L122](../../ios/BCR/Analyst/AnalystReportView.swift#L122) |
| `analyst.soon` | Bientôt | Coming soon | [AnalystView L242](../../ios/BCR/Analyst/AnalystView.swift#L242) |
| `analyst.spacing` | Écart moyen entre partenaires | Average partner spacing | [AnalystReportView L192](../../ios/BCR/Analyst/AnalystReportView.swift#L192) |
| `analyst.stack` | Avant et arrière | Front and back | [AnalystReportView L194](../../ios/BCR/Analyst/AnalystReportView.swift#L194) |
| `analyst.start` | Analyser ma vidéo | Analyze my video | [AnalystView L82](../../ios/BCR/Analyst/AnalystView.swift#L82) |
| `analyst.tag` | Annoter l’échange | Tag rally | — |
| `analyst.tag.end %@` | Finir l’échange commencé à %@ | End rally started at %@ | — |
| `analyst.tag.info` | Facultatif · Pendant la lecture, marque le service et la fin d’un échange pour ajouter les statistiques de ton côté. | Optional · Mark the serve and end of a rally during playback to add point stats for your side. | — |
| `analyst.tag.start` | Marquer le début | Mark rally start | — |
| `analyst.tags` | Mes échanges annotés | My tagged rallies | [AnalystReportView L257](../../ios/BCR/Analyst/AnalystReportView.swift#L257) |
| `analyst.tags.info` | Points gagnés sur les échanges annotés de ton côté. Les coups correspondent à la dernière frappe, tous joueurs confondus. Ces notes privées ne changent aucun score BCR. | Won / tagged on your side. Shot rows group points by the final stroke of either player. Private notes never affect BCR scores. | [AnalystReportView L258](../../ios/BCR/Analyst/AnalystReportView.swift#L258) |
| `analyst.team.info` | Les distances sont cumulées. Les vitesses sont les moyennes des deux joueurs. | Distance is combined. Pace is averaged across both players. | [AnalystSummary L122](../../ios/BCR/Analyst/AnalystSummary.swift#L122) |
| `analyst.terms` | Conditions d’utilisation | Terms of use | [AnalystView L316](../../ios/BCR/Analyst/AnalystView.swift#L316) |
| `analyst.title` | Analyste IA | AI Analyst | [AnalystView L119](../../ios/BCR/Analyst/AnalystView.swift#L119) |
| `analyst.totalTeam` | Distance cumulée des deux partenaires | Combined distance of both partners | — |
| `analyst.unavailable` | Solde impossible à confirmer. Réessaie pour récupérer un rapport en attente sans nouveau débit. | Couldn’t confirm your balance. Retry to recover a pending report without a second charge. | [AnalystView L460](../../ios/BCR/Analyst/AnalystView.swift#L460) |
| `analyst.unavailablePlan` ◇ | Pas encore offert à l’achat dans l’App Store | Not yet available for purchase on the App Store | [AnalystView L297](../../ios/BCR/Analyst/AnalystView.swift#L297) |
| `analyst.unlimited` | Analyses illimitées · Administration | Unlimited analyses · Administrator | [AnalystView L191](../../ios/BCR/Analyst/AnalystView.swift#L191) |
| `analyst.unreadable` | Choisis une vidéo lisible de 2 secondes à 3 heures. Aucun crédit utilisé. | Choose a readable video from 2 seconds to 3 hours long. No credit used. | [AnalystView L463](../../ios/BCR/Analyst/AnalystView.swift#L463) |
| `analyst.up` | Monter | Move up | [AnalystView L585](../../ios/BCR/Analyst/AnalystView.swift#L585) |
| `analyst.used` | Tu as utilisé toutes tes analyses | No analyses left | [AnalystView L200](../../ios/BCR/Analyst/AnalystView.swift#L200) |
| `analyst.valid %@` | Accès confirmé jusqu’au %@. | Access confirmed until %@. | — |
| `analyst.verification` ◇ | Achat Apple non confirmé. Restaure tes achats pour réessayer. | Apple purchase could not be confirmed. Restore purchases to retry. | [AnalystView L464](../../ios/BCR/Analyst/AnalystView.swift#L464) |
| `analyst.video` | Vidéo de match | Match video | [AnalystView L162](../../ios/BCR/Analyst/AnalystView.swift#L162) |
| `analyst.wait` | Préparation… | Getting ready… | [AnalystReplay L240](../../ios/BCR/Analyst/AnalystReplay.swift#L240) |
| `analyst.web.active` | Cet abonnement est géré sur le Web. | This subscription is managed on the web. | [AnalystView L226](../../ios/BCR/Analyst/AnalystView.swift#L226) |
| `analyst.web.pending` | Une opération de facturation est en attente sur ton compte. Actualise ton accès avant tout autre achat. | A billing update is pending on your account. Refresh your access before making another purchase. | [AnalystView L229](../../ios/BCR/Analyst/AnalystView.swift#L229) |
| `analyst.won` | Gagné | Won | [AnalystReportView L280](../../ios/BCR/Analyst/AnalystReportView.swift#L280) |
| `analyst.zone %lld %lld %@` | Rangée %1$lld, colonne %2$lld, %3$@ | Row %1$lld, column %2$lld, %3$@ | — |

### announcement

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `announcement.more` | En savoir plus | Learn more | [HomeView L331](../../ios/BCR/Screens/HomeView.swift#L331) |

### auth

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `auth.check.body %@` | Si %@ n'a pas encore de compte BCR, un lien vient de partir. Touche-le pour confirmer ton adresse, puis reviens ici pour te connecter. | If %@ has no BCR account yet, a link is on its way. Tap it to confirm your address, then come back here to sign in. | — |
| `auth.check.done` | J'ai confirmé, me connecter | I confirmed, sign me in | [WelcomeViews L756](../../ios/BCR/Screens/WelcomeViews.swift#L756) |
| `auth.check.existing` | Déjà un compte avec cette adresse ? Connecte-toi : aucun nouveau lien ne sera envoyé. | Already have an account with this address? Sign in: no new link will be sent. | [WelcomeViews L749](../../ios/BCR/Screens/WelcomeViews.swift#L749) |
| `auth.check.note` | Rien reçu ? Regarde dans tes courriels indésirables (pourriel). | Nothing yet? Check your spam or junk folder. | [WelcomeViews L646](../../ios/BCR/Screens/WelcomeViews.swift#L646) |
| `auth.check.resend` | Renvoyer le courriel | Resend the email | [WelcomeViews L759](../../ios/BCR/Screens/WelcomeViews.swift#L759) |
| `auth.check.resent` | Demande envoyée. Si un lien arrive, utilise seulement le plus récent. | Request sent. If a link arrives, use only the latest one. | [WelcomeViews L753](../../ios/BCR/Screens/WelcomeViews.swift#L753) |
| `auth.check.title` | Vérifie ta boîte courriel | Check your inbox | [WelcomeViews L640](../../ios/BCR/Screens/WelcomeViews.swift#L640) |
| `auth.continue` | Continuer | Continue | [WelcomeViews L470](../../ios/BCR/Screens/WelcomeViews.swift#L470) |
| `auth.create` | Créer mon compte | Create my account | [WelcomeViews L391](../../ios/BCR/Screens/WelcomeViews.swift#L391) |
| `auth.email` | Courriel | Email | [WelcomeViews L518](../../ios/BCR/Screens/WelcomeViews.swift#L518) |
| `auth.email.hint` | nom@exemple.ca | name@example.ca | [WelcomeViews L519](../../ios/BCR/Screens/WelcomeViews.swift#L519) |
| `auth.email.suggest %@` | Vérifie ton adresse. Voulais-tu écrire %@ ? Corrige-la, ou touche encore le bouton si elle est exacte. | Check your address. Did you mean %@? Correct it, or tap the button again if it is right. | — |
| `auth.error.closed` | La création de compte est fermée pour le moment. | Account creation is closed for now. | [Auth L50](../../ios/BCR/Data/Auth.swift#L50) |
| `auth.error.code` | Code incorrect ou expiré. Vérifie-le ou demande un nouveau code. | Incorrect or expired code. Check it or request a new one. | [Auth L47](../../ios/BCR/Data/Auth.swift#L47) |
| `auth.error.credentials` | Courriel ou mot de passe incorrect. | Incorrect email or password. | [Auth L43](../../ios/BCR/Data/Auth.swift#L43) |
| `auth.error.email` | Cette adresse courriel n'est pas valide. | This email address is not valid. | [Auth L48](../../ios/BCR/Data/Auth.swift#L48) |
| `auth.error.ended` | Ta session a pris fin. Connecte-toi de nouveau. | Your session ended. Please sign in again. | [Auth L51](../../ios/BCR/Data/Auth.swift#L51) |
| `auth.error.rate` | Trop d'essais. Réessaie dans quelques minutes. | Too many attempts. Try again in a few minutes. | [Auth L49](../../ios/BCR/Data/Auth.swift#L49) |
| `auth.error.unconfirmed` | Confirme d'abord ton adresse avec le lien reçu par courriel. | First confirm your address with the link sent by email. | [Auth L44](../../ios/BCR/Data/Auth.swift#L44) |
| `auth.error.weak` | Ce mot de passe est trop faible. Choisis-en un plus long. | This password is too weak. Choose a longer one. | [Auth L45](../../ios/BCR/Data/Auth.swift#L45) |
| `auth.forgot` | Mot de passe oublié | Forgot password | [WelcomeViews L544](../../ios/BCR/Screens/WelcomeViews.swift#L544) |
| `auth.have` | J'ai déjà un compte | I already have an account | [WelcomeViews L393](../../ios/BCR/Screens/WelcomeViews.swift#L393) |
| `auth.password` | Mot de passe | Password | [WelcomeViews L524](../../ios/BCR/Screens/WelcomeViews.swift#L524) |
| `auth.password.again` | Confirme le mot de passe | Confirm the password | [WelcomeViews L529](../../ios/BCR/Screens/WelcomeViews.swift#L529) |
| `auth.password.hint` | Ton mot de passe | Your password | [WelcomeViews L525](../../ios/BCR/Screens/WelcomeViews.swift#L525) |
| `auth.password.mismatch` | Les deux mots de passe sont différents. | The two passwords do not match. | [WelcomeViews L534](../../ios/BCR/Screens/WelcomeViews.swift#L534) |
| `auth.password.new` | Choisis un mot de passe | Choose a password | [WelcomeViews L525](../../ios/BCR/Screens/WelcomeViews.swift#L525) |
| `auth.password.rule` | 8 caractères ou plus. | 8 characters or more. | [WelcomeViews L536](../../ios/BCR/Screens/WelcomeViews.swift#L536) |
| `auth.recover.action` | Envoyer le code | Send the code | [WelcomeViews L633](../../ios/BCR/Screens/WelcomeViews.swift#L633) |
| `auth.recover.again` | Renvoyer ou changer d'adresse | Resend or change address | [WelcomeViews L669](../../ios/BCR/Screens/WelcomeViews.swift#L669) |
| `auth.recover.change` | Changer et me connecter | Change and sign in | [WelcomeViews L666](../../ios/BCR/Screens/WelcomeViews.swift#L666) |
| `auth.recover.code` | Code reçu | Code received | [WelcomeViews L648](../../ios/BCR/Screens/WelcomeViews.swift#L648) |
| `auth.recover.code.hint` | Chiffres du courriel | Digits from the email | [WelcomeViews L649](../../ios/BCR/Screens/WelcomeViews.swift#L649) |
| `auth.recover.lead` | Entre l'adresse de ton compte. Tu recevras un code pour choisir un nouveau mot de passe. | Enter your account address. You will receive a code to choose a new password. | [WelcomeViews L624](../../ios/BCR/Screens/WelcomeViews.swift#L624) |
| `auth.recover.password` | Nouveau mot de passe | New password | [WelcomeViews L655](../../ios/BCR/Screens/WelcomeViews.swift#L655) |
| `auth.recover.sent %@` | Si un compte BCR existe pour %@, un code vient de partir. Entre-le ici avec ton nouveau mot de passe. | If a BCR account exists for %@, a code is on its way. Enter it here with your new password. | — |
| `auth.signin.action` | Me connecter | Sign in | [WelcomeViews L557](../../ios/BCR/Screens/WelcomeViews.swift#L557) |
| `auth.signin.title` | Connexion | Sign in | [WelcomeViews L515](../../ios/BCR/Screens/WelcomeViews.swift#L515) |
| `auth.signup.action` | Créer mon compte | Create my account | [WelcomeViews L557](../../ios/BCR/Screens/WelcomeViews.swift#L557) |
| `auth.signup.lead` | Tu recevras un courriel pour confirmer ton adresse. | You will receive an email to confirm your address. | [WelcomeViews L516](../../ios/BCR/Screens/WelcomeViews.swift#L516) |
| `auth.signup.title` | Ton compte | Your account | [WelcomeViews L515](../../ios/BCR/Screens/WelcomeViews.swift#L515) |

### avatar

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `avatar.choose` | Choisir une photo | Choose a photo | [PlayersView L441](../../ios/BCR/Screens/PlayersView.swift#L441) |
| `avatar.crop` | Cadrer la photo | Crop photo | [AvatarCropView L69](../../ios/BCR/Screens/AvatarCropView.swift#L69) |
| `avatar.crop.help` | Déplace et agrandis ta photo pour placer ton visage dans le cercle. | Drag and zoom to position your face inside the circle. | [AvatarCropView L46](../../ios/BCR/Screens/AvatarCropView.swift#L46) |
| `avatar.edit` | Changer ma photo de profil | Change my profile photo | [PlayersView L462](../../ios/BCR/Screens/PlayersView.swift#L462) |
| `avatar.error` | Photo non enregistrée | Photo not saved | [PlayersView L474](../../ios/BCR/Screens/PlayersView.swift#L474) |
| `avatar.remove` | Retirer la photo | Remove photo | [PlayersView L444](../../ios/BCR/Screens/PlayersView.swift#L444) |
| `avatar.toolarge` | Cette image est trop lourde. Choisis une autre photo. | This image is too large. Choose another photo. | [PlayersView L503](../../ios/BCR/Screens/PlayersView.swift#L503) |
| `avatar.unreadable` | Cette image ne peut pas être lue. Choisis une autre photo. | This image can't be read. Choose another photo. | [PlayersView L490](../../ios/BCR/Screens/PlayersView.swift#L490) |
| `avatar.zoom` | Zoom | Zoom | [AvatarCropView L76](../../ios/BCR/Screens/AvatarCropView.swift#L76) |

### button

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `button.important` | Action importante | Important action | [ControlsPreview L43](../../ios/BCR/Preview/ControlsPreview.swift#L43) |

### card

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `card.title` | Carte et badges | Card and badges | [ControlsPreview L12](../../ios/BCR/Preview/ControlsPreview.swift#L12) |

### circuit

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `circuit.abc` | Circuit ABC | ABC circuit | [TournamentsView L234](../../ios/BCR/Screens/TournamentsView.swift#L234) |
| `circuit.canada` | Badminton Canada | Badminton Canada | [TournamentsView L236](../../ios/BCR/Screens/TournamentsView.swift#L236) |
| `circuit.rseq_university` | RSEQ universitaire | RSEQ university | [TournamentsView L235](../../ios/BCR/Screens/TournamentsView.swift#L235) |

### claim

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `claim.action` | Associer ma fiche | Link my profile | [WelcomeViews L855](../../ios/BCR/Screens/WelcomeViews.swift#L855) |
| `claim.error` | Aucune fiche libre ne correspond à ce nom et ce numéro. Vérifie l'orthographe exacte et le numéro, ou demande un examen plus tard. | No available profile matches this name and number. Check the exact spelling and the number, or request a review later. | [WelcomeViews L888](../../ios/BCR/Screens/WelcomeViews.swift#L888) |
| `claim.later` | Plus tard | Later | [WelcomeViews L859](../../ios/BCR/Screens/WelcomeViews.swift#L859) |
| `claim.lead` | Écris ton nom exactement comme à Badminton Canada et ton numéro de membre. BCR retrouve ta fiche, ta cote et tes résultats. | Enter your name exactly as at Badminton Canada and your member number. BCR finds your profile, rating and results. | [WelcomeViews L836](../../ios/BCR/Screens/WelcomeViews.swift#L836) |
| `claim.member` | Numéro de membre Badminton Canada | Badminton Canada member number | [WelcomeViews L844](../../ios/BCR/Screens/WelcomeViews.swift#L844) |
| `claim.member.detail` | Deux ou trois lettres puis des chiffres. Garde les zéros du début. | Two or three letters then digits. Keep the leading zeros. | [WelcomeViews L847](../../ios/BCR/Screens/WelcomeViews.swift#L847) |
| `claim.member.hint` | Par exemple QC00006 | For example QC00006 | [WelcomeViews L845](../../ios/BCR/Screens/WelcomeViews.swift#L845) |
| `claim.name` | Nom complet | Full name | [WelcomeViews L838](../../ios/BCR/Screens/WelcomeViews.swift#L838) |
| `claim.name.hint` | Prénom Nom | First Last | [WelcomeViews L839](../../ios/BCR/Screens/WelcomeViews.swift#L839) |
| `claim.title` | Associe ta fiche | Link your profile | [WelcomeViews L836](../../ios/BCR/Screens/WelcomeViews.swift#L836) |

### coach · version 2

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `coach.advice.attack` | Prends l’initiative | Take the initiative | — |
| `coach.advice.attack.drill` | Dès qu’un volant arrive haut à mi-court, attaque vers le bas. Exercice : enchaînement smash, déplacement vers le filet et kill, 3 séries de 10. | As soon as a shuttle comes high at mid-court, hit down. Drill: smash, move to the net and kill, 3 sets of 10. | — |
| `coach.advice.defence` | Défendez côte à côte | Defend side by side | — |
| `coach.advice.defence.drill` | Dès que votre équipe lève le volant, placez-vous côte à côte pour couvrir les smashs. Exercice : défense à deux contre un attaquant, 4 séries de 1 minute. | As soon as your team lifts, move side by side to cover smashes. Drill: two defenders against one attacker, 4 sets of 1 minute. | — |
| `coach.advice.finish` | Termine le point plus tôt | Finish the point earlier | — |
| `coach.advice.finish.drill` | Les longs échanges coûtent de l’énergie. Attaque dès que le volant arrive haut. Exercice : fractionné sur le terrain, 10 répétitions de 30 secondes intenses et 30 secondes de repos. | Long rallies cost energy. Attack as soon as the shuttle comes high. Drill: on-court intervals, 10 reps of 30 seconds hard and 30 seconds rest. | — |
| `coach.advice.front` | Prépare tes reculs | Prepare your backward movement | — |
| `coach.advice.front.drill` | Recule en pas chassés, épaule de côté, pour frapper derrière le volant. Exercice : 4 séries de 10 reculs avec frappe en ciseau. | Move back with chassé steps, shoulder turned, to hit behind the shuttle. Drill: 4 sets of 10 backward moves with a scissor-kick shot. | — |
| `coach.advice.lowerLifts` | Lève moins le volant | Lift less | — |
| `coach.advice.lowerLifts.drill` | Quand le volant arrive sous la bande, joue un contre-amorti ou une poussée plutôt qu’un lob. Exercice : 3 séries de 20 volants lancés au filet, en alternant contre-amorti droit et croisé. | When the shuttle drops below the tape, play a net shot or a push instead of a lift. Drill: 3 sets of 20 fed shuttles at the net, alternating straight and cross net shots. | — |
| `coach.advice.net` | Développe ton jeu au filet | Develop your net game | — |
| `coach.advice.net.drill` | Prends le volant le plus haut possible, raquette devant toi. Exercice : 3 séries de 15 volants lancés, contre-amorti puis kill sur le volant suivant. | Take the shuttle as high as possible, racket in front. Drill: 3 sets of 15 fed shuttles, net shot then kill on the next shuttle. | — |
| `coach.advice.rear` | Travaille ta sortie du fond de court | Work on leaving the rear court | — |
| `coach.advice.rear.drill` | Frappe en ciseau pour revenir plus vite vers l’avant. Exercice : shadow fond de court puis filet, 4 séries de 10 allers-retours. | Use a scissor kick to come forward faster. Drill: rear-court then net shadow, 4 sets of 10 round trips. | — |
| `coach.advice.rotation` | Passez plus souvent en attaque | Attack more often | — |
| `coach.advice.rotation.drill` | En double, on attaque en avant-arrière et on défend côte à côte. Exercice : après chaque smash, le joueur du fond reste au fond et son partenaire prend le filet, 5 séries de 2 minutes. | In doubles, you attack front and back and defend side by side. Drill: after each smash, the back player stays back and the partner takes the net, 5 sets of 2 minutes. | — |
| `coach.advice.split` | Travaille ton pas d’appel | Work on your split step | — |
| `coach.advice.split.drill` | Un petit saut d’appui au moment où l’adversaire frappe te fait partir plus vite. Exercice : shadow avec un pas d’appel à chaque frappe imaginaire, 5 séries de 45 secondes. | A small hop as your opponent hits gets you moving faster. Drill: shadow with a split step on every imaginary shot, 5 sets of 45 seconds. | — |
| `coach.advice.start` | Soigne ton début d’échange | Improve the start of your rallies | — |
| `coach.advice.start.drill` | Sers court et bas, puis prépare ta troisième frappe raquette haute. Exercice : 20 services courts visant le T, puis 10 enchaînements service et troisième frappe. | Serve short and low, then prepare your third shot with your racket up. Drill: 20 short serves aimed at the T, then 10 serve and third-shot sequences. | — |
| `coach.advice.vary` | Varie tes coups depuis le fond | Vary your shots from the back | — |
| `coach.advice.vary.drill` | Prépare le dégagé, l’amorti et le smash avec le même geste pour cacher ton intention. Exercice : routine de fond de court avec choix libre, 3 séries de 2 minutes. | Prepare clears, drops and smashes with the same motion to hide your intention. Drill: rear-court routine with free choice, 3 sets of 2 minutes. | — |
| `coach.average %@` | %@ frappes par échange en moyenne. | %@ shots per rally on average. | — |
| `coach.basis` | Points gagnés sur les points attribués. Les situations retenues ont au moins six résultats connus. La priorité correspond au taux de réussite le plus bas du côté sélectionné. | Wins out of decided points. Each situation has at least six known results. The focus reflects the selected side’s lowest win rate. | — |
| `coach.best` | Meilleur taux du match pour ce côté | This side’s best win rate | — |
| `coach.demo` | Dans l’exemple, les modifications sont temporaires. | Edits to the sample are temporary. | — |
| `coach.detected` | Le service compte comme première frappe. Les frappes manquées peuvent raccourcir les échanges mesurés. | The serve counts as shot one. Missed shots can shorten measured rallies. | — |
| `coach.direct` | Directe | Unforced | — |
| `coach.done` | Terminé | Done | [AnalystView L500](../../ios/BCR/Analyst/AnalystView.swift#L500) |
| `coach.drill.long` | Régularité · Joue 5 échanges de dix frappes en revenant en position entre les coups. Vise 4 séries complètes avant d’accélérer. | Consistency · Play 5 ten-shot rallies, recovering between shots. Complete 4 before increasing the pace. | — |
| `coach.drill.medium` | Construction · Joue 8 échanges de six frappes. Varie la profondeur après la quatrième et cherche à rester en équilibre sur 6 échanges. | Build-up · Play 8 six-shot rallies. Change depth after shot four and aim to stay balanced in 6 rallies. | — |
| `coach.drill.net` | Filet · Sur 10 volants courts, alterne contre-amorti droit et croisé. Compte combien de fois ton partenaire doit lever. | Net · On 10 short feeds, alternate straight and crosscourt net shots. Count how often your partner has to lift. | — |
| `coach.drill.receive` | Réception · Sur 12 services variés, alterne retour court et poussette. Vise 8 retours qui obligent le serveur à jouer sous le filet. | Receive · On 12 varied serves, alternate a net return and a push. Aim for 8 replies that force contact below net height. | — |
| `coach.drill.serve` | Service · Sur 10 services courts, vise le T puis prépare la troisième frappe. Compte les fois où tu évites une attaque immédiate. | Serve · Play 10 short serves to the T and prepare the third shot. Count how often you prevent an immediate attack. | — |
| `coach.drill.short` | Début de point · Joue 10 séquences de trois frappes en alternant le serveur. Vise 8 séquences sans faute et note où tu perds l’initiative. | Opening · Play 10 three-shot sequences, alternating servers. Aim for 8 without an error and note where you lose the initiative. | — |
| `coach.early` | Pertes en 1 à 3 frappes / pertes avec service détecté | Losses in 1–3 shots / losses with a detected serve | — |
| `coach.earlyReceive` | Dont en réception | Of which receiving | — |
| `coach.earlyServe` | Dont au service | Of which serving | — |
| `coach.enlarge` | Agrandir pour ajuster les coins | Enlarge to adjust corners | [AnalystView L491](../../ios/BCR/Analyst/AnalystView.swift#L491) |
| `coach.errors` | Fautes au filet ou en sortie | Net or out errors | — |
| `coach.fact.attack %@` | %@ de tes frappes sont des smashs ou des drives. | %@ of your shots are smashes or drives. | — |
| `coach.fact.build %@` | %@ de tes frappes sont des dégagés ou des amortis. | %@ of your shots are clears or drops. | — |
| `coach.fact.front %@` | %@ de ton temps à l’avant du terrain. | %@ of your time at the front of the court. | — |
| `coach.fact.lift %@` | %@ de tes frappes sont des lobs. | %@ of your shots are lifts. | — |
| `coach.fact.net %@` | %@ de tes frappes sont jouées au filet. | %@ of your shots are played at the net. | — |
| `coach.fact.parallel %@` | %@ du temps en formation côte à côte. | %@ of the time in side-by-side formation. | — |
| `coach.fact.rear %@` | %@ de ton temps au fond du terrain. | %@ of your time at the back of the court. | — |
| `coach.focus` | Priorité de travail | Training focus | — |
| `coach.forced` | Provoquée | Forced | — |
| `coach.group.attack` | Attaque · smash, drive | Attack · smash, drive | — |
| `coach.group.build` | Construction · dégagé, amorti | Construction · clear, drop | — |
| `coach.group.defence` | Défense · lob | Defence · lift | — |
| `coach.group.net` | Filet · contre-amorti, bloc | Net · net shot, block | — |
| `coach.high` | Lobs et dégagements / réponses classées du fond | Lifts and clears / classified backcourt replies | — |
| `coach.kind` | Type de faute | Error type | — |
| `coach.length` | Longueur des échanges | Rally length | [AnalystSummary L329](../../ios/BCR/Analyst/AnalystSummary.swift#L329) |
| `coach.long` | Échanges longs · 9 frappes et plus | Long rallies · 9+ shots | — |
| `coach.longest %lld %@` | Plus long échange · %lld frappes à %@ | Longest rally · %lld shots at %@ | — |
| `coach.medium` | Échanges moyens · 4 à 8 frappes | Medium rallies · 4–8 shots | — |
| `coach.more` | Plus | More | [AnalystReportView L57](../../ios/BCR/Analyst/AnalystReportView.swift#L57) |
| `coach.net` | Avec un coup au filet | With a net shot | — |
| `coach.netHelp` | Chaque échange avec au moins un coup au filet du côté indiqué compte une fois. Le résultat décrit tout l’échange. L’initiative et les contre-amortis ne sont pas isolés. | Each rally with a net shot by that side counts once. Results cover the entire rally. Initiative and hairpins are not isolated. | — |
| `coach.points` | Points gagnés / points attribués | Won / decided points | — |
| `coach.practice` | Recommandations pour ta prochaine séance | Recommendations for your next session | [AnalystSummary L280](../../ios/BCR/Analyst/AnalystSummary.swift#L280) |
| `coach.ratio` | Ratio coups gagnants / fautes directes (W/UE) | Winners / unforced errors (W/UE) | — |
| `coach.rear` | Fond de court · réponses rapides | Rear court · quick replies | — |
| `coach.rearHelp` | Part des réponses du dernier tiers jouées en 0,8 s ou moins après la frappe adverse. Seules les positions connues comptent. C’est un indice de pression possible. La profondeur du dégagement reste inconnue. | Share of back-third replies within 0.8 s of an opponent’s shot. Only tracked positions count. This can suggest pressure. Clear depth is unknown. | — |
| `coach.receive` | En réception | Receiving | — |
| `coach.review %lld %lld` | Fautes vérifiées · %lld sur %lld | Errors reviewed · %lld of %lld | — |
| `coach.rhythm` | Rythme des échanges | Rally rhythm | [AnalystSummary L273](../../ios/BCR/Analyst/AnalystSummary.swift#L273) |
| `coach.rhythm.long` | Échanges longs | Long rallies | — |
| `coach.rhythm.medium` | Échanges de longueur moyenne | Medium-length rallies | — |
| `coach.rhythm.short` | Échanges courts | Short rallies | — |
| `coach.serve` | Au service | Serving | — |
| `coach.short` | Échanges courts · 1 à 3 frappes | Short rallies · 1–3 shots | — |
| `coach.sparse` | Trop peu de résultats fiables pour dégager une tendance. Essaie un passage plus long où chaque service est visible. | Too few known outcomes to identify a trend. Try a longer clip with visible serves. | — |
| `coach.split %lld %lld` | Points perdus en trois frappes ou moins · %lld au service et %lld en réception. | Losses in three shots or fewer · %lld serving and %lld receiving. | — |
| `coach.strong` | Point fort | Strength | — |
| `coach.style` | Style de jeu | Playing style | [AnalystSummary L255](../../ios/BCR/Analyst/AnalystSummary.swift#L255) |
| `coach.style.attack` | Joueur offensif | Attacking player | — |
| `coach.style.attack.detail` | Tu cherches à finir le point : les smashs et les drives occupent une grande part de ton jeu. | You look to finish the point: smashes and drives make up a large part of your game. | — |
| `coach.style.build` | Joueur de construction | Construction player | — |
| `coach.style.build.detail` | Tu construis le point depuis le fond avec des dégagés et des amortis pour déplacer l’adversaire. | You build the point from the back with clears and drops to move your opponent. | — |
| `coach.style.defence` | Joueur défensif | Defensive player | — |
| `coach.style.defence.detail` | Tu lèves souvent le volant et défends depuis le fond. L’adversaire a plus souvent l’initiative. | You often lift and defend from the back. Your opponent has the initiative more often. | — |
| `coach.style.net` | Joueur de filet | Net player | — |
| `coach.style.net.detail` | Tu prends le filet : contre-amortis, blocs et jeu court obligent l’adversaire à lever. | You take the net: net shots, blocks and short play force your opponent to lift. | — |
| `coach.title` | Profil du match | Match profile | [AnalystSummary L252](../../ios/BCR/Analyst/AnalystSummary.swift#L252) |
| `coach.ue` | Fautes directes (UE) | Unforced errors (UE) | — |
| `coach.ueHelp` | Une faute directe survient sans pression adverse. Classe chaque faute détectée dans la section de vérification. Le ratio reste vide tant que la vérification est incomplète ou sans faute directe. Les fins inconnues sont exclues. | An unforced error occurs without pressure from the opponent. Review each detected error below. The ratio is blank until all are reviewed and at least one is unforced. Unknown endings are excluded. | — |
| `coach.unknown` | Le volant a été frappé, mais la trajectoire ne permet pas de reconnaître le geste. La frappe compte dans la longueur de l’échange et ne constitue pas une faute en soi. | A hit was detected but its path did not identify the shot type. It counts toward rally length and does not imply an error. | — |
| `coach.unsure` | À vérifier | Unreviewed | — |
| `coach.zoomHelp` | Fais glisser l’image pour te déplacer et les repères pour ajuster les coins. | Drag the image to pan and drag the markers to adjust the corners. | [AnalystView L511](../../ios/BCR/Analyst/AnalystView.swift#L511) |

### collection

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `collection.error` | Lecture en échec, nouvel essai prévu | Read failed, retry scheduled | [TournamentsView L475](../../ios/BCR/Screens/TournamentsView.swift#L475) |
| `collection.notread` | Pas encore lue | Not read yet | [TournamentsView L477](../../ios/BCR/Screens/TournamentsView.swift#L477) |
| `collection.stopped` | Lecture arrêtée | Reading stopped | [TournamentsView L476](../../ios/BCR/Screens/TournamentsView.swift#L476) |

### color

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `color.action` | Vif | Bright | [Brand L21](../../ios/BCR/Design/Brand.swift#L21) |
| `color.arena` | Arène | Arena | [Brand L23](../../ios/BCR/Design/Brand.swift#L23) |
| `color.maple` | Érable | Maple | [Brand L20](../../ios/BCR/Design/Brand.swift#L20) |
| `color.white` | Volant | Shuttle | [Brand L22](../../ios/BCR/Design/Brand.swift#L22) |

### contract

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `contract.accept` | J'ai lu le contrat et je l'accepte. | I have read the agreement and I accept it. | [WelcomeViews L1022](../../ios/BCR/Screens/WelcomeViews.swift#L1022) |
| `contract.sign` | Signer le contrat | Sign the agreement | [PhotoGallery L267](../../ios/BCR/Screens/PhotoGallery.swift#L267) |
| `contract.title` | Contrat photographe | Photographer agreement | [WelcomeViews L1011](../../ios/BCR/Screens/WelcomeViews.swift#L1011) |
| `contract.unavailable` | Le contrat photographe n'est pas encore publié. Ton compte est prêt : l'espace photographe s'ouvrira dès sa publication. | The photographer agreement is not published yet. Your account is ready: the photographer space will open as soon as it is published. | [WelcomeViews L1025](../../ios/BCR/Screens/WelcomeViews.swift#L1025) |

### control

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `control.title` | Champ et boutons | Field and buttons | [ControlsPreview L25](../../ios/BCR/Preview/ControlsPreview.swift#L25) |

### discipline

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `discipline.doubles` | Double | Doubles | [Format L150](../../ios/BCR/Data/Format.swift#L150) |
| `discipline.md` | Double masculin | Men's doubles | [Format L148](../../ios/BCR/Data/Format.swift#L148) |
| `discipline.md.short` | DH | MD | [RankingsView L49](../../ios/BCR/Screens/RankingsView.swift#L49) |
| `discipline.ms` | Simple masculin | Men's singles | [Format L145](../../ios/BCR/Data/Format.swift#L145) |
| `discipline.ms.short` | SH | MS | [RankingsView L47](../../ios/BCR/Screens/RankingsView.swift#L47) |
| `discipline.om` | Général hommes | Overall men | [RankingsView L58](../../ios/BCR/Screens/RankingsView.swift#L58) |
| `discipline.om.short` | Général H | Overall M | [RankingsView L45](../../ios/BCR/Screens/RankingsView.swift#L45) |
| `discipline.ow` | Général femmes | Overall women | [RankingsView L59](../../ios/BCR/Screens/RankingsView.swift#L59) |
| `discipline.ow.short` | Général F | Overall W | [RankingsView L46](../../ios/BCR/Screens/RankingsView.swift#L46) |
| `discipline.singles` | Simple | Singles | [Format L147](../../ios/BCR/Data/Format.swift#L147) |
| `discipline.unknown` | Discipline à préciser | Discipline to be confirmed | [Format L152](../../ios/BCR/Data/Format.swift#L152) |
| `discipline.wd` | Double féminin | Women's doubles | [Format L149](../../ios/BCR/Data/Format.swift#L149) |
| `discipline.wd.short` | DD | WD | [RankingsView L50](../../ios/BCR/Screens/RankingsView.swift#L50) |
| `discipline.ws` | Simple féminin | Women's singles | [Format L146](../../ios/BCR/Data/Format.swift#L146) |
| `discipline.ws.short` | SD | WS | [RankingsView L48](../../ios/BCR/Screens/RankingsView.swift#L48) |
| `discipline.xd` | Double mixte | Mixed doubles | [Format L151](../../ios/BCR/Data/Format.swift#L151) |
| `discipline.xd.short` | DX | XD | [RankingsView L51](../../ios/BCR/Screens/RankingsView.swift#L51) |

### division

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `division.a11y %@` | Division %@ | %@ division | — |
| `division.first %lld` | Encore %lld matchs avant la première division | %lld more matches before the first division | — |
| `division.first.one` | Encore 1 match avant la première division | 1 more match before the first division | [HomeView L440](../../ios/BCR/Screens/HomeView.swift#L440) |
| `division.next %@ %lld` | %1$@ dans %2$lld points | %1$@ in %2$lld points | — |
| `division.none %@` | %@ : pas encore de cote | %@: no rating yet | — |
| `division.top` | Division la plus haute | Highest division | [HomeView L438](../../ios/BCR/Screens/HomeView.swift#L438) |

### eligibility

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `eligibility.age` | Ton âge | Your age | [WelcomeViews L426](../../ios/BCR/Screens/WelcomeViews.swift#L426) |
| `eligibility.age.hint` | Par exemple 17 | For example 17 | [WelcomeViews L427](../../ios/BCR/Screens/WelcomeViews.swift#L427) |
| `eligibility.lead` | Ces renseignements servent seulement à vérifier que tu peux ouvrir un compte. BCR ne garde ni ton âge exact ni ta date de naissance. | This only checks that you can open an account. BCR keeps neither your exact age nor your date of birth. | [WelcomeViews L424](../../ios/BCR/Screens/WelcomeViews.swift#L424) |
| `eligibility.province` | Ta province | Your province | [WelcomeViews L434](../../ios/BCR/Screens/WelcomeViews.swift#L434) |
| `eligibility.province.none` | Choisir | Choose | [WelcomeViews L437](../../ios/BCR/Screens/WelcomeViews.swift#L437) |
| `eligibility.title` | Avant de commencer | Before you start | [WelcomeViews L424](../../ios/BCR/Screens/WelcomeViews.swift#L424) |
| `eligibility.understood` | J'ai compris | I understand | [WelcomeViews L456](../../ios/BCR/Screens/WelcomeViews.swift#L456) |
| `eligibility.understood.detail` | Ta fiche sportive et tes résultats sont publics. Ton courriel reste privé et n'est jamais affiché. | Your sports profile and results are public. Your email stays private and is never shown. | [WelcomeViews L457](../../ios/BCR/Screens/WelcomeViews.swift#L457) |
| `eligibility.young` | Il faut avoir 14 ans ou plus pour ouvrir un compte. Demande à un parent d'ouvrir son propre compte en mode Coach / Parent. | You must be 14 or older to open an account. Ask a parent to open their own account in Coach / Parent mode. | [WelcomeViews L430](../../ios/BCR/Screens/WelcomeViews.swift#L430) |

### error

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `error.generic` | Le service ne répond pas comme prévu. Réessaie dans un instant. | The service did not respond as expected. Try again in a moment. | [Auth L46](../../ios/BCR/Data/Auth.swift#L46) |
| `error.offline` | Connexion impossible. Vérifie ton réseau puis réessaie. | Can't connect. Check your network and try again. | [Auth L52](../../ios/BCR/Data/Auth.swift#L52) |
| `error.stale` | La liste a été mise à jour. Recharge-la. | The list was updated. Reload it. | [BCRClient L129](../../ios/BCR/Data/BCRClient.swift#L129) |

### event

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `event.draw` | Tableau | Draw | [TournamentsView L435](../../ios/BCR/Screens/TournamentsView.swift#L435) |
| `event.draw.all` | Tous les tableaux | All draws | [TournamentsView L436](../../ios/BCR/Screens/TournamentsView.swift#L436) |
| `event.nodays.message` | Les tableaux sont accessibles dès que l’organisateur les publie chez Badminton Canada. | Draws are available once the organizer publishes them on Badminton Canada. | [TournamentsView L281](../../ios/BCR/Screens/TournamentsView.swift#L281) |
| `event.nodays.title` | Aucun match publié dans BCR | No matches published in BCR | [TournamentsView L280](../../ios/BCR/Screens/TournamentsView.swift#L280) |
| `event.nomatches.message` | Aucune rencontre n'a été reçue pour cette journée. | No matches have been received for this day. | [TournamentsView L429](../../ios/BCR/Screens/TournamentsView.swift#L429) |
| `event.nomatches.title` | Aucune rencontre | No matches | [TournamentsView L428](../../ios/BCR/Screens/TournamentsView.swift#L428) |
| `event.screen` | Tournoi | Tournament | [AnnouncementViews L51](../../ios/BCR/Screens/AnnouncementViews.swift#L51) |
| `event.source.draws` | Voir les tableaux | View draws | [TournamentsView L318](../../ios/BCR/Screens/TournamentsView.swift#L318) |
| `event.source.winners` | Voir le palmarès officiel | View official winners | [TournamentsView L318](../../ios/BCR/Screens/TournamentsView.swift#L318) |
| `event.timing.finished` | Terminé | Finished | [TournamentsView L210](../../ios/BCR/Screens/TournamentsView.swift#L210) |
| `event.timing.ongoing` | En cours | In progress | [TournamentsView L201](../../ios/BCR/Screens/TournamentsView.swift#L201) |
| `event.timing.upcoming` | À venir | Upcoming | [TournamentsView L206](../../ios/BCR/Screens/TournamentsView.swift#L206) |
| `event.winners` | Gagnants par catégorie | Winners by category | [TournamentsView L339](../../ios/BCR/Screens/TournamentsView.swift#L339) |
| `event.winners.empty` | Aucune finale publiée dans BCR | No finals published in BCR | [TournamentsView L337](../../ios/BCR/Screens/TournamentsView.swift#L337) |
| `event.winners.hint` | Consulte le palmarès officiel pour les catégories sans finale publiée dans BCR. | See the official results for categories without a published final in BCR. | [TournamentsView L337](../../ios/BCR/Screens/TournamentsView.swift#L337) |

### events

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `events.empty.message` | Les tournois apparaîtront ici dès la prochaine collecte du calendrier. | Tournaments will appear here after the next calendar collection. | [TournamentsView L131](../../ios/BCR/Screens/TournamentsView.swift#L131) |
| `events.empty.title` | Aucun tournoi pour l'instant | No tournaments yet | [TournamentsView L131](../../ios/BCR/Screens/TournamentsView.swift#L131) |
| `events.favorites` | Tournois favoris | Favourite tournaments | [TournamentsView L45](../../ios/BCR/Screens/TournamentsView.swift#L45) |
| `events.favorites.empty` | Aucun tournoi favori | No favourite tournaments | [TournamentsView L103](../../ios/BCR/Screens/TournamentsView.swift#L103) |
| `events.favorites.hint` | Ouvre un tournoi, puis touche l’étoile en haut à droite pour le retrouver ici. | Open a tournament, then tap the star at the top right to find it here. | [TournamentsView L103](../../ios/BCR/Screens/TournamentsView.swift#L103) |
| `events.next14` | Les 14 prochains jours | Next 14 days | [TournamentsView L137](../../ios/BCR/Screens/TournamentsView.swift#L137) |
| `events.none.message` | Essaie un autre mot du titre. | Try another word from the title. | [TournamentsView L105](../../ios/BCR/Screens/TournamentsView.swift#L105) |
| `events.none.title` | Aucun tournoi trouvé | No tournaments found | [TournamentsView L105](../../ios/BCR/Screens/TournamentsView.swift#L105) |
| `events.remaining` | En cours et passés | Current and past | [TournamentsView L140](../../ios/BCR/Screens/TournamentsView.swift#L140) |
| `events.scope.all` | Tous | All | [TournamentsView L10](../../ios/BCR/Screens/TournamentsView.swift#L10) |
| `events.scope.main` | Principaux | Main | [TournamentsView L11](../../ios/BCR/Screens/TournamentsView.swift#L11) |
| `events.scope.other` | Autres | Others | — |
| `events.search` | Chercher un tournoi | Search tournaments | [TournamentsView L34](../../ios/BCR/Screens/TournamentsView.swift#L34) |
| `events.title` | Tournois | Tournaments | [TournamentsView L32](../../ios/BCR/Screens/TournamentsView.swift#L32) |

### explore

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `explore.nearby` | Joueurs de ton niveau | Players at your level | [MoreViews L276](../../ios/BCR/Screens/MoreViews.swift#L276) |

### favorites

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `favorites.add` | Ajouter aux favoris | Add to favourites | [FavoriteViews L46](../../ios/BCR/Screens/FavoriteViews.swift#L46) |
| `favorites.empty` | Tape au moins deux lettres, puis touche l’étoile à côté d’un joueur pour le retrouver ici. | Type at least two letters, then tap the star next to a player to see them here. | [FavoriteViews L76](../../ios/BCR/Screens/FavoriteViews.swift#L76) |
| `favorites.remove` | Retirer des favoris | Remove from favourites | [FavoriteViews L46](../../ios/BCR/Screens/FavoriteViews.swift#L46) |
| `favorites.title` | Mes favoris | My favourites | [FavoriteViews L71](../../ios/BCR/Screens/FavoriteViews.swift#L71) |

### field

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `field.hint` | Saisis un libellé | Enter a label | [ControlsPreview L28](../../ios/BCR/Preview/ControlsPreview.swift#L28) |
| `field.title` | Texte du badge | Badge text | [ControlsPreview L28](../../ios/BCR/Preview/ControlsPreview.swift#L28) |

### h2h

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `h2h.career` | Carrière en simple | Singles career | [HeadToHeadView L129](../../ios/BCR/Screens/HeadToHeadView.swift#L129) |
| `h2h.empty.message` | Les adversaires de simple apparaissent ici dès qu'un match validé est publié. | Singles opponents appear here as soon as a validated match is published. | [HeadToHeadView L20](../../ios/BCR/Screens/HeadToHeadView.swift#L20) |
| `h2h.empty.title` | Aucun adversaire | No opponents yet | [HeadToHeadView L20](../../ios/BCR/Screens/HeadToHeadView.swift#L20) |
| `h2h.matches %lld` | %lld matchs ensemble | %lld matches against each other | — |
| `h2h.rating %@` | Cote BCR · %@ | BCR rating · %@ | — |
| `h2h.record.a11y %lld %lld` | %1$lld victoires, %2$lld défaites | %1$lld wins, %2$lld losses | — |
| `h2h.results` | Résultats | Results | [HeadToHeadView L145](../../ios/BCR/Screens/HeadToHeadView.swift#L145) |
| `h2h.screen` | Face-à-face | Head to head | [HeadToHeadView L104](../../ios/BCR/Screens/HeadToHeadView.swift#L104) |
| `h2h.tab` | H2H | H2H | [PlayersView L351](../../ios/BCR/Screens/PlayersView.swift#L351) |
| `h2h.vs` | VS | VS | [HeadToHeadView L171](../../ios/BCR/Screens/HeadToHeadView.swift#L171) |
| `h2h.winrate` | Taux de victoire | Win rate | [HeadToHeadView L136](../../ios/BCR/Screens/HeadToHeadView.swift#L136) |
| `h2h.wins` | Victoires | Wins | [HeadToHeadView L114](../../ios/BCR/Screens/HeadToHeadView.swift#L114) |

### hero

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `hero.1.body` | Résultats, progression et photos de tes matchs, au même endroit. | Results, progress and photos of your matches, all in one place. | [HomeView L243](../../ios/BCR/Screens/HomeView.swift#L243) |
| `hero.1.tag` | Ta fiche | Your profile | [HomeView L243](../../ios/BCR/Screens/HomeView.swift#L243) |
| `hero.1.title` | Tu joues.<br>Le système publie. | You play.<br>The system publishes. | [HomeView L243](../../ios/BCR/Screens/HomeView.swift#L243) |
| `hero.2.body` | En simple, en double et en mixte, calculée sur les tournois reconnus du Québec et du Canada. | Singles, doubles and mixed, calculated from recognized tournaments in Québec and Canada. | [HomeView L244](../../ios/BCR/Screens/HomeView.swift#L244) |
| `hero.2.tag` | Cote BCR | BCR rating | [HomeView L244](../../ios/BCR/Screens/HomeView.swift#L244) |
| `hero.2.title` | Une cote indépendante. | An independent rating. | [HomeView L244](../../ios/BCR/Screens/HomeView.swift#L244) |
| `hero.3.body` | Seuls les résultats validés à la source sont publiés. | Only results validated at the source are published. | [HomeView L245](../../ios/BCR/Screens/HomeView.swift#L245) |
| `hero.3.tag` | Tournois | Tournaments | [HomeView L245](../../ios/BCR/Screens/HomeView.swift#L245) |
| `hero.3.title` | Des résultats vérifiés. | Verified results. | [HomeView L245](../../ios/BCR/Screens/HomeView.swift#L245) |

### highlights

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `highlights.unavailable` | Vidéo indisponible | Video unavailable | [ReelsView L287](../../ios/BCR/Screens/ReelsView.swift#L287) |

### home

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `home.events` | Tournois récents | Recent tournaments | — |
| `home.myevents` | Mes tournois | My tournaments | [EventPlanViews L91](../../ios/BCR/Screens/EventPlanViews.swift#L91) |
| `home.myrating` | Ta cote | Your rating | [HomeView L414](../../ios/BCR/Screens/HomeView.swift#L414) |
| `home.players` | Joueurs | Players | [HomeView L87](../../ios/BCR/Screens/HomeView.swift#L87) |
| `home.players.body` | Toutes les fiches sont publiques, même sans compte. | Every profile is public, even without an account. | [HomeView L386](../../ios/BCR/Screens/HomeView.swift#L386) |
| `home.players.title` | Chercher un joueur | Find a player | [HomeView L385](../../ios/BCR/Screens/HomeView.swift#L385) |
| `home.reels` | Moments forts | Highlights | [HomeView L60](../../ios/BCR/Screens/HomeView.swift#L60) |
| `home.reels.body` | Les meilleurs échanges filmés pendant les lives BCR, en format vertical. Ils apparaîtront ici dès leur mise en ligne. | The best rallies filmed during BCR live streams, in vertical format. They will appear here as soon as they are online. | [HomeView L61](../../ios/BCR/Screens/HomeView.swift#L61) |

### journal

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `journal.archive` | Toutes les éditions | All editions | [JournalViews L27](../../ios/BCR/Screens/JournalViews.swift#L27) |
| `journal.archive.screen` | Éditions du Journal | Journal editions | [JournalViews L670](../../ios/BCR/Screens/JournalViews.swift#L670) |
| `journal.cover` | En couverture | On the cover | [JournalViews L321](../../ios/BCR/Screens/JournalViews.swift#L321) |
| `journal.cover.player %@` | En couverture : %@ | On the cover: %@ | — |
| `journal.empty.message` | Le Journal BCR paraît le 1er de chaque mois à 19 h, heure de Montréal. | The BCR Journal comes out on the 1st of each month at 7 p.m., Montréal time. | [JournalViews L674](../../ios/BCR/Screens/JournalViews.swift#L674) |
| `journal.empty.title` | Aucune édition parue | No edition yet | [JournalViews L674](../../ios/BCR/Screens/JournalViews.swift#L674) |
| `journal.highlights` | Moments forts | Highlights | [JournalViews L245](../../ios/BCR/Screens/JournalViews.swift#L245) |
| `journal.matches %lld` | %lld matchs validés ce mois-ci | %lld validated matches this month | — |
| `journal.mentions` | Mentions du mois | Monthly mentions | [JournalViews L237](../../ios/BCR/Screens/JournalViews.swift#L237) |
| `journal.mine` | Ton mois en chiffres | Your month in numbers | [JournalViews L373](../../ios/BCR/Screens/JournalViews.swift#L373) |
| `journal.mine.body` | Tes matchs, tes cotes et ton meilleur moment du mois. | Your matches, ratings and best moment of the month. | [JournalViews L374](../../ios/BCR/Screens/JournalViews.swift#L374) |
| `journal.missing.message` | Cette édition n’est pas encore parue ou a été retirée. | This edition is not out yet or has been withdrawn. | [JournalViews L179](../../ios/BCR/Screens/JournalViews.swift#L179) |
| `journal.missing.title` | Édition indisponible | Edition unavailable | [JournalViews L179](../../ios/BCR/Screens/JournalViews.swift#L179) |
| `journal.name` | Le Journal BCR | The BCR Journal | [JournalViews L109](../../ios/BCR/Screens/JournalViews.swift#L109) |
| `journal.new` | Nouvelle édition | New edition | [JournalViews L55](../../ios/BCR/Screens/JournalViews.swift#L55) |
| `journal.personal.best` | Ton meilleur moment | Your best moment | [JournalViews L912](../../ios/BCR/Screens/JournalViews.swift#L912) |
| `journal.personal.games` | Manches | Games | [JournalViews L877](../../ios/BCR/Screens/JournalViews.swift#L877) |
| `journal.personal.in` | Tu figures dans cette édition. | You are in this edition. | [JournalViews L846](../../ios/BCR/Screens/JournalViews.swift#L846) |
| `journal.personal.matches` | Matchs | Matches | [JournalViews L873](../../ios/BCR/Screens/JournalViews.swift#L873) |
| `journal.personal.none.message` | Aucun match validé n’a été trouvé pour ce mois. | No validated match was found for this month. | [JournalViews L881](../../ios/BCR/Screens/JournalViews.swift#L881) |
| `journal.personal.none.title` | Aucun match ce mois-ci | No matches this month | [JournalViews L880](../../ios/BCR/Screens/JournalViews.swift#L880) |
| `journal.personal.out` | Tu n’es pas dans l’édition publique ce mois-ci. Voici quand même ton mois. | You are not in the public edition this month. Here is your month anyway. | [JournalViews L846](../../ios/BCR/Screens/JournalViews.swift#L846) |
| `journal.personal.ratings` | Cotes en fin de mois | Ratings at month end | [JournalViews L886](../../ios/BCR/Screens/JournalViews.swift#L886) |
| `journal.personal.record` | Victoires-défaites | Wins-losses | [JournalViews L874](../../ios/BCR/Screens/JournalViews.swift#L874) |
| `journal.personal.tournaments` | Tournois | Tournaments | [JournalViews L876](../../ios/BCR/Screens/JournalViews.swift#L876) |
| `journal.rank %lld` | %lldᵉ | No. %lld | — |
| `journal.ranked %lld` | %lld classés | %lld ranked | — |
| `journal.rankings` | Classements | Rankings | [JournalViews L538](../../ios/BCR/Screens/JournalViews.swift#L538) |
| `journal.rankings.ages` | Meneurs par catégorie d’âge | Leaders by age group | [JournalViews L552](../../ios/BCR/Screens/JournalViews.swift#L552) |
| `journal.rankings.elite` | Élite canadienne | Canadian elite | [JournalViews L540](../../ios/BCR/Screens/JournalViews.swift#L540) |
| `journal.rankings.provinces` | Meneurs par province | Leaders by province | [JournalViews L547](../../ios/BCR/Screens/JournalViews.swift#L547) |
| `journal.read` | Lire l’édition | Read the edition | [JournalViews L75](../../ios/BCR/Screens/JournalViews.swift#L75) |
| `journal.screen` | Journal BCR | BCR Journal | [JournalViews L194](../../ios/BCR/Screens/JournalViews.swift#L194) |
| `journal.winner` | Gagnant | Winner | [JournalViews L524](../../ios/BCR/Screens/JournalViews.swift#L524) |

### list

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `list.all` | Voir tout | See all | — |
| `list.more` | Afficher plus | Show more | [Components L358](../../ios/BCR/Design/Components.swift#L358) |

### live

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `live.badge` | En direct | Live | [LiveViews L16](../../ios/BCR/Screens/LiveViews.swift#L16) |
| `live.banner %@` | En direct : %@ | Live: %@ | — |
| `live.close` | Quitter le direct | Leave the live stream | [LiveViews L304](../../ios/BCR/Screens/LiveViews.swift#L304) |
| `live.count %lld` | Directs : %lld | Live streams: %lld | — |
| `live.dismiss` | Masquer la notification du direct | Hide the live notification | [LiveViews L155](../../ios/BCR/Screens/LiveViews.swift#L155) |
| `live.ended` | Le live est terminé. | The live has ended. | [YouTubeLiveViews L214](../../ios/BCR/Screens/YouTubeLiveViews.swift#L214) |
| `live.failed` | Diffusion indisponible pour l'instant. | The live stream is unavailable right now. | [LiveViews L84](../../ios/BCR/Screens/LiveViews.swift#L84) |
| `live.games` | manches | games | [YouTubeLiveViews L302](../../ios/BCR/Screens/YouTubeLiveViews.swift#L302) |
| `live.join` | Rejoindre en spectateur | Join as a spectator | [LiveViews L146](../../ios/BCR/Screens/LiveViews.swift#L146) |
| `live.loading` | Connexion au direct… | Connecting to the live stream… | [LiveViews L80](../../ios/BCR/Screens/LiveViews.swift#L80) |
| `live.points` | points | points | [YouTubeLiveViews L302](../../ios/BCR/Screens/YouTubeLiveViews.swift#L302) |
| `live.section` | En direct | Live now | [TournamentsView L115](../../ios/BCR/Screens/TournamentsView.swift#L115) |
| `live.sound.off` | Couper le son | Mute | [LiveViews L332](../../ios/BCR/Screens/LiveViews.swift#L332) |
| `live.sound.on` | Activer le son | Turn sound on | [LiveViews L332](../../ios/BCR/Screens/LiveViews.swift#L332) |
| `live.spectator` | Spectateur | Spectator | [LiveViews L283](../../ios/BCR/Screens/LiveViews.swift#L283) |
| `live.upcoming` | À venir | Upcoming | [YouTubeLiveViews L119](../../ios/BCR/Screens/YouTubeLiveViews.swift#L119) |
| `live.upcoming.banner %@` | Live à venir : %@ | Upcoming live: %@ | — |
| `live.watch` | Regarder le live | Watch the live | [YouTubeLiveViews L144](../../ios/BCR/Screens/YouTubeLiveViews.swift#L144) |

### match

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `match.hidden` | Joueur masqué | Hidden player | [HeadToHeadView L299](../../ios/BCR/Screens/HeadToHeadView.swift#L299) |
| `match.mistake` | Une erreur ? | Something wrong? | [TournamentsView L593](../../ios/BCR/Screens/TournamentsView.swift#L593) |
| `match.report` | Signaler une erreur | Report a mistake | [TournamentsView L594](../../ios/BCR/Screens/TournamentsView.swift#L594) |
| `match.report.detail` | Réservé au titulaire connecté d'une fiche de ce match. | For the signed-in owner of a profile in this match. | [TournamentsView L594](../../ios/BCR/Screens/TournamentsView.swift#L594) |
| `match.screen` | Match | Match | [TournamentsView L566](../../ios/BCR/Screens/TournamentsView.swift#L566) |
| `match.winner` | Gagnant | Winner | [TournamentsView L645](../../ios/BCR/Screens/TournamentsView.swift#L645) |

### me

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `me.amateur` | Créer une fiche amateur | Create an amateur profile | [MoreViews L84](../../ios/BCR/Screens/MoreViews.swift#L84) |
| `me.amateur.detail` | Pour jouer sans numéro Badminton Canada. | To play without a Badminton Canada number. | [MoreViews L84](../../ios/BCR/Screens/MoreViews.swift#L84) |
| `me.athlete.body` | Ta fiche est associée à ton compte. Retrouve ta cote, ton classement et tes résultats. | Your profile is linked to your account. Find your rating, ranking and results. | [MoreViews L149](../../ios/BCR/Screens/MoreViews.swift#L149) |
| `me.avatar` | Photo de profil et bannière | Profile photo and banner | — |
| `me.avatar.detail` | Avec le service photo. | With the photo service. | — |
| `me.body` | Associe ta fiche avec ton nom et ton numéro Badminton Canada pour retrouver tout ton historique. | Link your profile with your name and Badminton Canada number to find your full history. | [MoreViews L149](../../ios/BCR/Screens/MoreViews.swift#L149) |
| `me.claim` | Associer ma fiche | Link my profile | [MoreViews L68](../../ios/BCR/Screens/MoreViews.swift#L68) |
| `me.edit` | Modifier ma fiche | Edit my profile | [MoreViews L82](../../ios/BCR/Screens/MoreViews.swift#L82) |
| `me.edit.detail` | Bio, club, ville, province, main et disciplines. | Bio, club, city, province, hand and disciplines. | [MoreViews L82](../../ios/BCR/Screens/MoreViews.swift#L82) |
| `me.find.player` | Trouver un joueur | Find a player | [MoreViews L71](../../ios/BCR/Screens/MoreViews.swift#L71) |
| `me.follower.body` | Touche l’étoile à côté d’un nom pour retrouver le joueur ici et dans Joueurs. | Tap the star beside a name to see the player here and in Players. | [MoreViews L150](../../ios/BCR/Screens/MoreViews.swift#L150) |
| `me.follower.title` | Tes joueurs | Your players | [MoreViews L141](../../ios/BCR/Screens/MoreViews.swift#L141) |
| `me.group.account` | Compte | Account | [MoreViews L345](../../ios/BCR/Screens/MoreViews.swift#L345) |
| `me.group.data` | Mes données | My data | — |
| `me.group.profile` | Ma fiche | My profile | — |
| `me.guest.body` | Ouvre Réglages pour te connecter et associer ta fiche. Tu peux déjà ajouter des joueurs à tes favoris. | Open Settings to sign in and link your profile. You can already add players to your favourites. | [MoreViews L152](../../ios/BCR/Screens/MoreViews.swift#L152) |
| `me.history` | Historique de ma cote | My rating history | [MoreViews L86](../../ios/BCR/Screens/MoreViews.swift#L86) |
| `me.history.detail` | Semaine par semaine, en simple, double et mixte. | Week by week, in singles, doubles and mixed. | [MoreViews L86](../../ios/BCR/Screens/MoreViews.swift#L86) |
| `me.menu` | Menu | Menu | [MoreViews L22](../../ios/BCR/Screens/MoreViews.swift#L22) |
| `me.mode` | Mode | Mode | — |
| `me.open` | Voir ma fiche | View my profile | [MoreViews L66](../../ios/BCR/Screens/MoreViews.swift#L66) |
| `me.photographer` | Espace photographe | Photographer space | [MoreViews L74](../../ios/BCR/Screens/MoreViews.swift#L74) |
| `me.photographer.body` | Mets tes photos de tournoi en ligne sur bcrapp.ca et publie-les sur les fiches des joueurs. | Put your tournament photos online at bcrapp.ca and publish them on players' profiles. | [MoreViews L151](../../ios/BCR/Screens/MoreViews.swift#L151) |
| `me.photographer.title` | Tes photos | Your photos | [MoreViews L142](../../ios/BCR/Screens/MoreViews.swift#L142) |
| `me.reports` | Mes signalements | My reports | [MoreViews L87](../../ios/BCR/Screens/MoreViews.swift#L87) |
| `me.reports.detail` | Suivre ou retirer une erreur signalée sur un match. | Track or withdraw a match error report. | [MoreViews L87](../../ios/BCR/Screens/MoreViews.swift#L87) |
| `me.review` | Demander un examen | Request a review | [MoreViews L83](../../ios/BCR/Screens/MoreViews.swift#L83) |
| `me.review.detail` | Si l'association automatique ne fonctionne pas. | If automatic linking doesn't work. | [MoreViews L83](../../ios/BCR/Screens/MoreViews.swift#L83) |
| `me.signin` | Créer un compte ou me connecter | Create an account or sign in | [AnalystView L89](../../ios/BCR/Analyst/AnalystView.swift#L89) |
| `me.state.guest` | Invité | Guest | [MoreViews L94](../../ios/BCR/Screens/MoreViews.swift#L94) |
| `me.stats` | Mes statistiques | My stats | [MoreViews L85](../../ios/BCR/Screens/MoreViews.swift#L85) |
| `me.stats.detail` | Victoires, manches, partenaires et forme récente. | Wins, games, partners and recent form. | [MoreViews L85](../../ios/BCR/Screens/MoreViews.swift#L85) |
| `me.switch` | Changer de mode | Switch mode | [MoreViews L332](../../ios/BCR/Screens/MoreViews.swift#L332) |
| `me.title` | Ta fiche BCR | Your BCR profile | [MoreViews L143](../../ios/BCR/Screens/MoreViews.swift#L143) |
| `me.untag` | Photos où je suis identifié | Photos I'm tagged in | [MoreViews L88](../../ios/BCR/Screens/MoreViews.swift#L88) |
| `me.untag.detail` | Retirer mon identification d'une photo. | Remove my tag from a photo. | [MoreViews L88](../../ios/BCR/Screens/MoreViews.swift#L88) |

### milestones

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `milestones.empty` | Aucun jalon dans cette discipline pour l'instant. | No milestones in this discipline yet. | [PlayersView L708](../../ios/BCR/Screens/PlayersView.swift#L708) |
| `milestones.error` | Les jalons n'ont pas pu être chargés. | Milestones could not be loaded. | [PlayersView L704](../../ios/BCR/Screens/PlayersView.swift#L704) |
| `milestones.rank %lld` | Rang %lld | Rank %lld | — |
| `milestones.title` | Jalons | Milestones | [PlayersView L656](../../ios/BCR/Screens/PlayersView.swift#L656) |
| `milestones.week %@` | Semaine du %@ | Week of %@ | — |

### mode

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `mode.athlete` | Joueur | Player | [MoreViews L96](../../ios/BCR/Screens/MoreViews.swift#L96) |
| `mode.athlete.f1` | Ta fiche associée à ton numéro de membre Badminton Canada. | Your profile linked to your Badminton Canada member number. | [WelcomeViews L343](../../ios/BCR/Screens/WelcomeViews.swift#L343) |
| `mode.athlete.f2` | Ta cote BCR, ton classement et tous tes résultats. | Your BCR rating, your ranking and all your results. | [WelcomeViews L343](../../ios/BCR/Screens/WelcomeViews.swift#L343) |
| `mode.athlete.f3` | Tes partenaires, tes statistiques et ta forme récente. | Your partners, your statistics and your recent form. | [WelcomeViews L343](../../ios/BCR/Screens/WelcomeViews.swift#L343) |
| `mode.athlete.f4` | Ta bio, ton club, ta raquette et tes réseaux sur ta fiche. | Your bio, club, racket and social links on your profile. | [WelcomeViews L343](../../ios/BCR/Screens/WelcomeViews.swift#L343) |
| `mode.athlete.summary` | Ta fiche, ta cote, tes résultats et tes partenaires. | Your profile, rating, results and partners. | [WelcomeViews L334](../../ios/BCR/Screens/WelcomeViews.swift#L334) |
| `mode.coach` | Coach | Coach | [MoreViews L97](../../ios/BCR/Screens/MoreViews.swift#L97) |
| `mode.follower` | Coach / Parent | Coach / Parent | [WelcomeViews L327](../../ios/BCR/Screens/WelcomeViews.swift#L327) |
| `mode.follower.f1` | Rechercher n'importe quel joueur. | Search for any player. | [WelcomeViews L344](../../ios/BCR/Screens/WelcomeViews.swift#L344) |
| `mode.follower.f2` | Mettre tes joueurs en favoris. | Add your players to favourites. | [WelcomeViews L344](../../ios/BCR/Screens/WelcomeViews.swift#L344) |
| `mode.follower.f3` | Suivre leurs résultats, leur cote et leur classement. | Follow their results, rating and ranking. | [WelcomeViews L344](../../ios/BCR/Screens/WelcomeViews.swift#L344) |
| `mode.follower.summary` | Suis tes joueurs et mets-les en favoris. | Follow your players and add them to favourites. | [WelcomeViews L335](../../ios/BCR/Screens/WelcomeViews.swift#L335) |
| `mode.follower.which` | Tu es | You are | [WelcomeViews L377](../../ios/BCR/Screens/WelcomeViews.swift#L377) |
| `mode.parent` | Parent | Parent | [MoreViews L97](../../ios/BCR/Screens/MoreViews.swift#L97) |
| `mode.photographer` | Photographe | Photographer | [MoreViews L98](../../ios/BCR/Screens/MoreViews.swift#L98) |
| `mode.photographer.f1` | Signer le contrat photographe. | Sign the photographer agreement. | [WelcomeViews L345](../../ios/BCR/Screens/WelcomeViews.swift#L345) |
| `mode.photographer.f2` | Mettre tes photos de tournoi en ligne sur bcrapp.ca. | Put your tournament photos online at bcrapp.ca. | [WelcomeViews L345](../../ios/BCR/Screens/WelcomeViews.swift#L345) |
| `mode.photographer.f3` | Identifier les joueurs et publier sur leurs fiches et la tienne. | Tag players and publish on their profiles and yours. | [WelcomeViews L345](../../ios/BCR/Screens/WelcomeViews.swift#L345) |
| `mode.photographer.summary` | Publie tes photos sur les fiches des joueurs. | Publish your photos on player profiles. | [WelcomeViews L336](../../ios/BCR/Screens/WelcomeViews.swift#L336) |

### more

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `more.explore` | Explorer | Explore | [MoreViews L208](../../ios/BCR/Screens/MoreViews.swift#L208) |
| `more.photographer` | Photographe | Photographer | [MoreViews L239](../../ios/BCR/Screens/MoreViews.swift#L239) |
| `more.players` | Joueurs | Players | [MoreViews L236](../../ios/BCR/Screens/MoreViews.swift#L236) |
| `more.settings` | Réglages | Settings | [MoreViews L46](../../ios/BCR/Screens/MoreViews.swift#L46) |

### photo

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `photo.all` | Voir les photos sur bcrapp.ca | See photos on bcrapp.ca | [PhotoGallery L135](../../ios/BCR/Screens/PhotoGallery.swift#L135) |
| `photo.buy` | Acheter | Buy | [PhotoGallery L196](../../ios/BCR/Screens/PhotoGallery.swift#L196) |
| `photo.flow` | Choisis un tournoi, ajoute tes photos et fixe ton prix. Sélectionne les joueurs visibles pour publier aussi sur leurs fiches. | Choose a tournament, add your photos and set your price. Select the players shown to also publish on their profiles. | [PhotoGallery L245](../../ios/BCR/Screens/PhotoGallery.swift#L245) |
| `photo.more` | Voir plus de photos | Show more photos | [PhotoGallery L130](../../ios/BCR/Screens/PhotoGallery.swift#L130) |
| `photo.open` | Agrandir la photo | Enlarge photo | [PhotoGallery L108](../../ios/BCR/Screens/PhotoGallery.swift#L108) |
| `photo.signed` | Contrat accepté | Contract accepted | [PhotoGallery L247](../../ios/BCR/Screens/PhotoGallery.swift#L247) |
| `photo.studio` | Vendre mes photos | Sell my photos | [PhotoGallery L258](../../ios/BCR/Screens/PhotoGallery.swift#L258) |
| `photo.web` | Mets tes photos de tournoi en ligne sur bcrapp.ca, avec ce même compte BCR. | Put your tournament photos online at bcrapp.ca, with this same BCR account. | [PhotoGallery L244](../../ios/BCR/Screens/PhotoGallery.swift#L244) |

### photographer

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `photographer.contract` | Contrat photographe | Photographer agreement | — |
| `photographer.contract.detail` | Signe d'abord le contrat de diffusion. | Sign the publishing agreement first. | [PhotoGallery L266](../../ios/BCR/Screens/PhotoGallery.swift#L266) |
| `photographer.credit` | Nom de crédit | Credit name | — |
| `photographer.credit.detail` | Le nom affiché sous tes photos, facultatif. | The name shown under your photos, optional. | — |
| `photographer.group.photos` | Mes photos | My photos | [PhotoGallery L242](../../ios/BCR/Screens/PhotoGallery.swift#L242) |
| `photographer.group.start` | Pour commencer | Getting started | — |
| `photographer.intro` | Les photographes BCR publient les photos des matchs et identifient les joueurs. Cet espace ouvrira avec la connexion et le service photo. | BCR photographers publish match photos and tag players. This space opens with sign-in and the photo service. | — |
| `photographer.mine` | Suivi de mes photos | Track my photos | — |
| `photographer.mine.detail` | État du traitement et suppression. | Processing status and deletion. | — |
| `photographer.publish` | Publier | Publish | — |
| `photographer.publish.detail` | Les photos publiées apparaissent sur la fiche des joueurs. | Published photos appear on players' profiles. | — |
| `photographer.tag` | Identifier les joueurs | Tag players | — |
| `photographer.tag.detail` | Choisir le tournoi, la rencontre, puis les joueurs. | Pick the tournament, the match, then the players. | — |
| `photographer.upload` | Téléverser des photos | Upload photos | — |
| `photographer.upload.detail` | Les originaux reçoivent le logo BCR et une vignette. | Originals get the BCR logo and a thumbnail. | — |

### photos

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `photos.count %lld` | Photos publiées : %lld. Leur affichage arrive avec le service photo. | Published photos: %lld. Viewing arrives with the photo service. | — |
| `photos.error` | Photos indisponibles pour l'instant. | Photos are unavailable right now. | [PhotoGallery L119](../../ios/BCR/Screens/PhotoGallery.swift#L119) |
| `photos.many %lld` | Photos publiées : %lld et plus. Leur affichage arrive avec le service photo. | Published photos: %lld or more. Viewing arrives with the photo service. | — |
| `photos.none` | Aucune photo publiée pour l'instant. | No published photos yet. | [PhotoGallery L124](../../ios/BCR/Screens/PhotoGallery.swift#L124) |
| `photos.title` | Photos | Photos | [PhotoGallery L208](../../ios/BCR/Screens/PhotoGallery.swift#L208) |

### plan

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `plan.all` | Toutes les fonctions à l’unité | All pay-as-you-go features | [AnalystView L267](../../ios/BCR/Analyst/AnalystView.swift#L267) |
| `plan.cad` | CAD | CAD | [AnalystView L311](../../ios/BCR/Analyst/AnalystView.swift#L311) |
| `plan.cad.month` | CAD / mois | CAD / month | [AnalystView L311](../../ios/BCR/Analyst/AnalystView.swift#L311) |
| `plan.everyone` | Ouvert à tous les comptes | Open to all accounts | [AnalystView L268](../../ios/BCR/Analyst/AnalystView.swift#L268) |
| `plan.extra` | Analyses en plus à l’unité | Buy extra analyses individually | [AnalystView L267](../../ios/BCR/Analyst/AnalystView.swift#L267) |
| `plan.five` | 5 analyses par mois | 5 analyses per month | [AnalystView L267](../../ios/BCR/Analyst/AnalystView.swift#L267) |
| `plan.going` | Dans Mes tournois | In My tournaments | [EventPlanViews L31](../../ios/BCR/Screens/EventPlanViews.swift#L31) |
| `plan.going.hint` | Retire ce tournoi de Mes tournois. | Removes this tournament from My tournaments. | [EventPlanViews L38](../../ios/BCR/Screens/EventPlanViews.swift#L38) |
| `plan.going.note` | Rappel sur l’accueil jusqu’à la fin du tournoi. Ton inscription officielle se fait auprès de l’organisateur. | Reminder on the home screen until the tournament ends. Register officially with the organizer. | [EventPlanViews L40](../../ios/BCR/Screens/EventPlanViews.swift#L40) |
| `plan.join` | J’y participe | I’m playing | [EventPlanViews L31](../../ios/BCR/Screens/EventPlanViews.swift#L31) |
| `plan.join.hint` | Ajoute ce tournoi à Mes tournois sur l’accueil. | Adds this tournament to My tournaments on the home screen. | [EventPlanViews L38](../../ios/BCR/Screens/EventPlanViews.swift#L38) |
| `plan.keep` | Crédits à l’unité conservés | Keep your single-use credits | [AnalystView L268](../../ios/BCR/Analyst/AnalystView.swift#L268) |
| `plan.one` | 1 vidéo à analyser | 1 video analysis | [AnalystView L265](../../ios/BCR/Analyst/AnalystView.swift#L265) |
| `plan.replay` | Relecture des échanges | Rally replay | [AnalystView L265](../../ios/BCR/Analyst/AnalystView.swift#L265) |
| `plan.reset` | Nouveau solde chaque mois, sans report | Monthly reset, no rollover | [AnalystView L267](../../ios/BCR/Analyst/AnalystView.swift#L267) |
| `plan.saved` ◇ | Rapport conservé sur l’iPhone | Report saved on your iPhone | [AnalystView L265](../../ios/BCR/Analyst/AnalystView.swift#L265) |
| `plan.shots` | Frappes et déplacements | Shots and court movement | [AnalystView L265](../../ios/BCR/Analyst/AnalystView.swift#L265) |
| `plan.unlimited` | Analyses illimitées | Unlimited analyses | [AnalystView L268](../../ios/BCR/Analyst/AnalystView.swift#L268) |

### player

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `player.amateur` | Profil amateur | Amateur profile | [PlayersView L113](../../ios/BCR/Screens/PlayersView.swift#L113) |
| `player.claim` | Associer cette fiche à mon compte | Link this profile to my account | [PlayersView L256](../../ios/BCR/Screens/PlayersView.swift#L256) |
| `player.claim.short` | C'est ma fiche | This is me | [PlayersView L254](../../ios/BCR/Screens/PlayersView.swift#L254) |
| `player.elite` | Joueur de division Élite | Elite division player | [DivisionViews L132](../../ios/BCR/Design/DivisionViews.swift#L132) |
| `player.screen` | Fiche joueur | Player profile | [PlayersView L210](../../ios/BCR/Screens/PlayersView.swift#L210) |
| `player.unavailable` | Cette fiche n'est pas disponible. | This profile is not available. | [HeadToHead L170](../../ios/BCR/Data/HeadToHead.swift#L170) |
| `player.winrate %lld` | %lld %% de victoires | %lld%% win rate | — |

### players

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `players.hint.message` | Tape au moins deux lettres du nom. | Type at least two letters of the name. | [PlayersView L56](../../ios/BCR/Screens/PlayersView.swift#L56) |
| `players.hint.title` | Trouve un joueur | Find a player | [PlayersView L56](../../ios/BCR/Screens/PlayersView.swift#L56) |
| `players.none.message` | Vérifie l'orthographe ou essaie le début du nom. | Check the spelling or try the start of the name. | [PlayersView L63](../../ios/BCR/Screens/PlayersView.swift#L63) |
| `players.none.title` | Aucun joueur trouvé | No players found | [PlayersView L63](../../ios/BCR/Screens/PlayersView.swift#L63) |
| `players.search` | Nom du joueur | Player name | [MoreViews L211](../../ios/BCR/Screens/MoreViews.swift#L211) |
| `players.title` | Joueurs | Players | [PlayersView L26](../../ios/BCR/Screens/PlayersView.swift#L26) |
| `players.tournaments %lld` | %lld tournois en 12 mois | %lld tournaments in 12 months | — |
| `players.tournaments.one` | 1 tournoi en 12 mois | 1 tournament in 12 months | [PlayersView L101](../../ios/BCR/Screens/PlayersView.swift#L101) |

### pool

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `pool.doubles` | Double | Doubles | [Format L161](../../ios/BCR/Data/Format.swift#L161) |
| `pool.mixed` | Mixte | Mixed | [Format L162](../../ios/BCR/Data/Format.swift#L162) |
| `pool.singles` | Simple | Singles | [Format L160](../../ios/BCR/Data/Format.swift#L160) |

### position

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `position.error` | Classement indisponible pour l'instant. | Rankings are unavailable right now. | — |
| `position.gender_unknown` | En attente de vérification | Pending review | — |
| `position.inactive` | Hors classement : aucun match depuis 12 mois | Unranked: no match in 12 months | — |
| `position.no_rating` | Pas encore de cote | No rating yet | — |
| `position.none` | Ce joueur n'a pas encore de cote BCR. | This player has no BCR rating yet. | — |
| `position.pending` | Mise à jour en cours | Update in progress | [PlayersView L626](../../ios/BCR/Screens/PlayersView.swift#L626) |
| `position.provisional %lld` | Encore %lld matchs avant d'être classé | %lld more matches before being ranked | — |
| `position.provisional.one` | Encore 1 match avant d'être classé | 1 more match before being ranked | — |
| `position.title` | Classement | Rankings | [PlayersView L352](../../ios/BCR/Screens/PlayersView.swift#L352) |

### profile

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `profile.ranks` | Rang par discipline | Rank by discipline | [PlayersView L291](../../ios/BCR/Screens/PlayersView.swift#L291) |

### progress

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `progress.a11y %@ %@` | Courbe de la cote, de %1$@ à %2$@ | Rating curve, from %1$@ to %2$@ | — |
| `progress.best %@` | Record %@ | Best %@ | — |
| `progress.curve %@` | Cote BCR · %@ | BCR rating · %@ | — |
| `progress.empty` | Pas encore assez de semaines pour tracer une courbe. | Not enough weeks yet to draw a curve. | [PlayersView L691](../../ios/BCR/Screens/PlayersView.swift#L691) |
| `progress.partial` | Une valeur par semaine. Seules les 1 000 entrées les plus récentes de la chronologie sont lues. | One value per week. Only the 1,000 most recent timeline entries are read. | [PlayersView L679](../../ios/BCR/Screens/PlayersView.swift#L679) |
| `progress.partial.established` | Une valeur par semaine, à partir de la cote établie. Seules les 1 000 entrées les plus récentes de la chronologie sont lues. | One value per week, from the established rating. Only the 1,000 most recent timeline entries are read. | [PlayersView L678](../../ios/BCR/Screens/PlayersView.swift#L678) |
| `progress.tab` | Progression | Progress | [PlayersView L349](../../ios/BCR/Screens/PlayersView.swift#L349) |
| `progress.weekly` | Une valeur par semaine, du lundi au dimanche. | One value per week, Monday to Sunday. | [PlayersView L677](../../ios/BCR/Screens/PlayersView.swift#L677) |
| `progress.weekly.established` | Une valeur par semaine, du lundi au dimanche, à partir de la cote établie (15 matchs). | One value per week, Monday to Sunday, from the established rating (15 matches). | [PlayersView L676](../../ios/BCR/Screens/PlayersView.swift#L676) |

### province

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `province.AB` | Alberta | Alberta | — |
| `province.BC` | Colombie-Britannique | British Columbia | — |
| `province.MB` | Manitoba | Manitoba | — |
| `province.NB` | Nouveau-Brunswick | New Brunswick | — |
| `province.NL` | Terre-Neuve-et-Labrador | Newfoundland and Labrador | — |
| `province.NS` | Nouvelle-Écosse | Nova Scotia | — |
| `province.NT` | Territoires du Nord-Ouest | Northwest Territories | — |
| `province.NU` | Nunavut | Nunavut | — |
| `province.ON` | Ontario | Ontario | — |
| `province.PE` | Île-du-Prince-Édouard | Prince Edward Island | — |
| `province.QC` | Québec | Quebec | — |
| `province.SK` | Saskatchewan | Saskatchewan | — |
| `province.YT` | Yukon | Yukon | — |

### rank

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `rank.of %lld` | sur %lld | of %lld | — |
| `rank.ordinal %lld` | %lldᵉ | #%lld | — |

### rankings

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `rankings.about` | À propos de ce classement | About this ranking | [RankingsView L117](../../ios/BCR/Screens/RankingsView.swift#L117) |
| `rankings.age.all` | Tous les âges | All ages | [RankingsView L247](../../ios/BCR/Screens/RankingsView.swift#L247) |
| `rankings.age.choose` | Choisir la catégorie d'âge | Choose the age group | [RankingsView L251](../../ios/BCR/Screens/RankingsView.swift#L251) |
| `rankings.age.short` | Âge | Age | [RankingsView L244](../../ios/BCR/Screens/RankingsView.swift#L244) |
| `rankings.board.choose` | Choisir la liste | Choose the list | [RankingsView L234](../../ios/BCR/Screens/RankingsView.swift#L234) |
| `rankings.choose` | Choisir le classement | Choose a ranking | [RankingsView L438](../../ios/BCR/Screens/RankingsView.swift#L438) |
| `rankings.empty.action` | Chercher un joueur | Find a player | [RankingsView L354](../../ios/BCR/Screens/RankingsView.swift#L354) |
| `rankings.explain` | Comprendre ma cote | How my rating works | [RankingsView L117](../../ios/BCR/Screens/RankingsView.swift#L117) |
| `rankings.matches %lld` | %lld matchs | %lld matches | — |
| `rankings.me` | Toi | You | [RankingsView L170](../../ios/BCR/Screens/RankingsView.swift#L170) |
| `rankings.move.down %lld` | Descend de %lld places | Down %lld places | — |
| `rankings.move.new` | Nouveau | New | [Components L542](../../ios/BCR/Design/Components.swift#L542) |
| `rankings.move.same` | Même place | No change | — |
| `rankings.move.up %lld` | Monte de %lld places | Up %lld places | — |
| `rankings.national.empty.message` | Le classement officiel de Badminton Canada s'affichera ici après sa première collecte, puis sera mis à jour chaque semaine. | Badminton Canada's official ranking will appear here after its first collection, then update every week. | [RankingsView L328](../../ios/BCR/Screens/RankingsView.swift#L328) |
| `rankings.national.empty.title` | Classement national à venir | National ranking coming soon | [RankingsView L327](../../ios/BCR/Screens/RankingsView.swift#L327) |
| `rankings.national.none.message` | Aucun joueur de cette province dans cette liste. | No player from this province in this list. | [RankingsView L334](../../ios/BCR/Screens/RankingsView.swift#L334) |
| `rankings.national.none.title` | Aucune entrée | No entries | [RankingsView L333](../../ios/BCR/Screens/RankingsView.swift#L333) |
| `rankings.national.week %@` | Semaine %@ | Week %@ | — |
| `rankings.none.message %lld %lld` | Pour être classé, il faut au moins %1$lld matchs dans la discipline et un match dans les %2$lld derniers mois. | To be ranked, a player needs at least %1$lld matches in the discipline and a match in the last %2$lld months. | — |
| `rankings.none.title` | Aucun joueur classé pour l'instant | No ranked players yet | [RankingsView L283](../../ios/BCR/Screens/RankingsView.swift#L283) |
| `rankings.note.bcr` | Où te situes-tu en simple, en double et en mixte ? Ta cote BCR évolue selon tes résultats validés et le niveau de tes adversaires. Une victoire contre un joueur mieux coté peut te faire gagner plus de points.<br><br>Pour entrer au classement, joue 15 matchs dans la discipline, dont au moins un dans les 12 derniers mois. Le Général fait la moyenne de tes cotes classées. | See where you stand in singles, doubles and mixed doubles. Your BCR rating reflects your verified results and the strength of your opponents. Beating a higher-rated player can earn you more points.<br><br>To qualify, play 15 matches in the discipline, including at least one in the past 12 months. Overall averages your ranked ratings. | [RankingsView L267](../../ios/BCR/Screens/RankingsView.swift#L267) |
| `rankings.note.canada` | Classement officiel publié chaque semaine par Badminton Canada, repris tel quel : rangs, points et tournois ne sont pas recalculés par BCR. | Official ranking published weekly by Badminton Canada, shown as is: ranks, points and tournaments are not recalculated by BCR. | [RankingsView L267](../../ios/BCR/Screens/RankingsView.swift#L267) |
| `rankings.points %@` | %@ pts | %@ pts | — |
| `rankings.province.choose` | Choisir une province | Choose a province | [RankingsView L491](../../ios/BCR/Screens/RankingsView.swift#L491) |
| `rankings.scope.canada` | Canada | Canada | [PlayerAlerts L180](../../ios/BCR/Data/PlayerAlerts.swift#L180) |
| `rankings.scope.canada.short` | CAN | CAN | — |
| `rankings.source.bcr` | Cote BCR | BCR rating | [RankingsView L10](../../ios/BCR/Screens/RankingsView.swift#L10) |
| `rankings.source.canada` | Badminton Canada | Badminton Canada | [RankingsView L11](../../ios/BCR/Screens/RankingsView.swift#L11) |
| `rankings.title` | Classements | Rankings | [RankingsView L447](../../ios/BCR/Screens/RankingsView.swift#L447) |
| `rankings.tournaments %lld` | Tournois : %lld | Tournaments: %lld | — |
| `rankings.updated %@` | Mise à jour : %@ | Updated %@ | — |

### rating

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `rating.established` | Établie | Established | [PlayersView L563](../../ios/BCR/Screens/PlayersView.swift#L563) |
| `rating.none` | Pas encore de cote | No rating yet | [PlayersView L558](../../ios/BCR/Screens/PlayersView.swift#L558) |
| `rating.provisional` | Provisoire | Provisional | [PlayerUpdates L14](../../ios/BCR/Data/PlayerUpdates.swift#L14) |
| `rating.uncertainty %lld` | Plus ou moins %lld points | Plus or minus %lld points | — |

### reels

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `reels.close` | Fermer les moments forts | Close highlights | [ReelsView L105](../../ios/BCR/Screens/ReelsView.swift#L105) |
| `reels.next` | Glisse vers le haut | Swipe up | [HomeView L61](../../ios/BCR/Screens/HomeView.swift#L61) |
| `reels.open %lld` | Moment fort %lld, bientôt | Highlight %lld, coming soon | — |
| `reels.placeholder.body` | Les meilleurs échanges filmés pendant les lives BCR s'afficheront ici en plein écran. | The best rallies filmed during BCR live streams will play here full screen. | [ReelsView L219](../../ios/BCR/Screens/ReelsView.swift#L219) |
| `reels.placeholder.title` | Moment fort à venir | Highlight coming soon | [ReelsView L215](../../ios/BCR/Screens/ReelsView.swift#L215) |

### report

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `report.contact` | Écrire à BCR | Contact BCR | [ReportLink L41](../../ios/BCR/Design/ReportLink.swift#L41) |
| `report.photo` | Signaler cette photo | Report this photo | [ReportLink L40](../../ios/BCR/Design/ReportLink.swift#L40) |
| `report.photo.subject` | Signaler une photo BCR | Report a BCR photo | [ReportLink L54](../../ios/BCR/Design/ReportLink.swift#L54) |
| `report.player` | Signaler cette fiche | Report this profile | [ReportLink L39](../../ios/BCR/Design/ReportLink.swift#L39) |
| `report.player.subject` | Signaler une fiche BCR | Report a BCR profile | [ReportLink L52](../../ios/BCR/Design/ReportLink.swift#L52) |

### sample

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `sample.body` | Simple et double | Singles and doubles | [IdentityPreview L60](../../ios/BCR/Preview/IdentityPreview.swift#L60) |
| `sample.display` | Badminton | Badminton | [IdentityPreview L58](../../ios/BCR/Preview/IdentityPreview.swift#L58) |
| `sample.figures` | 0123456789 | 0123456789 | [IdentityPreview L62](../../ios/BCR/Preview/IdentityPreview.swift#L62) |

### search

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `search.clear` | Effacer la recherche | Clear search | [Components L227](../../ios/BCR/Design/Components.swift#L227) |

### season

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `season.rate %lld %@` | %1$lld %% de victoires en %2$@ | %1$lld%% wins in %2$@ | — |

### settings

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `settings.account.error` | Impossible de terminer l’opération. Réessaie. | Couldn’t complete this action. Try again. | [MoreViews L436](../../ios/BCR/Screens/MoreViews.swift#L436) |
| `settings.delete` | Supprimer mon compte | Delete my account | [MoreViews L355](../../ios/BCR/Screens/MoreViews.swift#L355) |
| `settings.delete.action` | Supprimer définitivement | Delete permanently | [MoreViews L425](../../ios/BCR/Screens/MoreViews.swift#L425) |
| `settings.delete.confirm` | Supprimer ton compte BCR ? | Delete your BCR account? | [MoreViews L419](../../ios/BCR/Screens/MoreViews.swift#L419) |
| `settings.delete.detail` ◇ | Ton compte, ton courriel, tes préférences et ta photo de profil sont supprimés définitivement, ici et sur le serveur. Ta fiche sportive et tes résultats officiels restent publics. Les commandes de photos payées et les contrats de photographe sont gardés, sans ton nom. Un abonnement Apple s’annule à part, dans les réglages de ton compte Apple. | Your account, email, preferences and profile photo are permanently deleted, here and on the server. Your player profile and official results stay public. Paid photo orders and photographer contracts are kept, without your name. An Apple subscription must be cancelled separately in your Apple account settings. | [MoreViews L360](../../ios/BCR/Screens/MoreViews.swift#L360) |
| `settings.delete.failed` | Le compte n’a pas pu être supprimé | Your account could not be deleted | [MoreViews L429](../../ios/BCR/Screens/MoreViews.swift#L429) |
| `settings.erase` | Supprimer mes données | Delete my data | [MoreViews L342](../../ios/BCR/Screens/MoreViews.swift#L342) |
| `settings.erase.account` ◇ | La suppression efface tes favoris et tes rapports d’analyse sur cet iPhone, réinitialise les statistiques d’utilisation et te déconnecte. Ton compte en ligne et tes données sur le serveur sont conservés. | This deletes your favourites and analysis reports on this iPhone, resets usage tracking and signs you out. Your online account and server data are kept. | [MoreViews L347](../../ios/BCR/Screens/MoreViews.swift#L347) |
| `settings.erase.confirm` ◇ | Supprimer mes données de cet iPhone ? | Delete my data from this iPhone? | [MoreViews L413](../../ios/BCR/Screens/MoreViews.swift#L413) |
| `settings.erase.guest` ◇ | La suppression efface les favoris du mode invité sur cet iPhone, réinitialise les statistiques d’utilisation et te ramène à l’accueil de connexion. | This deletes guest favourites on this iPhone, resets usage tracking and returns you to the sign-in screen. | [MoreViews L347](../../ios/BCR/Screens/MoreViews.swift#L347) |
| `settings.language` | Langue de l'app | App language | [MoreViews L371](../../ios/BCR/Screens/MoreViews.swift#L371) |
| `settings.source` | Données | Data | [MoreViews L395](../../ios/BCR/Screens/MoreViews.swift#L395) |
| `settings.source.footer` | Version de développement reliée à la préproduction BCR. | Development build connected to BCR staging. | [MoreViews L408](../../ios/BCR/Screens/MoreViews.swift#L408) |
| `settings.source.value` | Préproduction | Pre-production | [MoreViews L393](../../ios/BCR/Screens/MoreViews.swift#L393) |
| `settings.switch` | Changer de compte ou de mode | Switch account or mode | [MoreViews L329](../../ios/BCR/Screens/MoreViews.swift#L329) |
| `settings.switchAccount` | Changer de compte | Switch accounts | [MoreViews L333](../../ios/BCR/Screens/MoreViews.swift#L333) |
| `settings.version` | Version | Version | [MoreViews L405](../../ios/BCR/Screens/MoreViews.swift#L405) |

### share

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `share.cta.message` | et découvre ton classement au Canada. | and find out your ranking in Canada. | [ProfileShare L358](../../ios/BCR/Screens/ProfileShare.swift#L358) |
| `share.cta.title` ◇ | Rejoins BCR sur l'App Store | Join BCR on the App Store | [ProfileShare L355](../../ios/BCR/Screens/ProfileShare.swift#L355) |
| `share.failed` | Impossible de préparer l'image. Réessaie dans un instant. | Couldn't prepare the image. Try again in a moment. | [ProfileShare L108](../../ios/BCR/Screens/ProfileShare.swift#L108) |
| `share.profile` | Partager la fiche | Share profile | [ProfileShare L103](../../ios/BCR/Screens/ProfileShare.swift#L103) |
| `share.provisional` | Provisoire | Provisional | [ProfileShare L336](../../ios/BCR/Screens/ProfileShare.swift#L336) |
| `share.rating.best` | Meilleure cote BCR | Best BCR rating | [ProfileShare L308](../../ios/BCR/Screens/ProfileShare.swift#L308) |
| `share.season` | Bilan sur 12 mois | Last 12 months | [ProfileShare L247](../../ios/BCR/Screens/ProfileShare.swift#L247) |
| `share.tagline` | La cote du badminton au Canada | Canada's badminton rating | [ProfileShare L204](../../ios/BCR/Screens/ProfileShare.swift#L204) |
| `share.winrate` | de victoires | win rate | [ProfileShare L244](../../ios/BCR/Screens/ProfileShare.swift#L244) |

### slogan

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `slogan.first` | Tu joues. | You play. | [IdentityPreview L9](../../ios/BCR/Preview/IdentityPreview.swift#L9) |
| `slogan.second` | Le système publie. | The system posts. | [IdentityPreview L10](../../ios/BCR/Preview/IdentityPreview.swift#L10) |

### soon

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `soon.fold.closed` | Fermé | Collapsed | [Components L507](../../ios/BCR/Design/Components.swift#L507) |
| `soon.fold.count %lld` | %lld fonctions en préparation | %lld features in progress | — |
| `soon.fold.open` | Ouvert | Expanded | [Components L507](../../ios/BCR/Design/Components.swift#L507) |
| `soon.fold.title` | À venir | Coming soon | [Components L490](../../ios/BCR/Design/Components.swift#L490) |
| `soon.hint` | Pas encore disponible dans l'app. | Not available in the app yet. | [Components L443](../../ios/BCR/Design/Components.swift#L443) |

### state

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `state.choose` | Changer d’état | Change state | [ControlsPreview L58](../../ios/BCR/Preview/ControlsPreview.swift#L58) |
| `state.empty` | Vide | Empty | [ControlsPreview L59](../../ios/BCR/Preview/ControlsPreview.swift#L59) |
| `state.error` | Erreur | Error | [ControlsPreview L61](../../ios/BCR/Preview/ControlsPreview.swift#L61) |
| `state.failed` | Chargement impossible | Unable to load content | [BCRContent L18](../../ios/BCR/Design/BCRContent.swift#L18) |
| `state.loading` | Chargement | Loading | [BCRContent L13](../../ios/BCR/Design/BCRContent.swift#L13) |
| `state.missing` | Aucun contenu à afficher | No content to display | [BCRContent L15](../../ios/BCR/Design/BCRContent.swift#L15) |
| `state.ready` | Prêt | Ready | [ControlsPreview L62](../../ios/BCR/Preview/ControlsPreview.swift#L62) |
| `state.success` | Contenu disponible | Content available | [ControlsPreview L68](../../ios/BCR/Preview/ControlsPreview.swift#L68) |
| `state.title` | États d’une carte | Card states | [ControlsPreview L57](../../ios/BCR/Preview/ControlsPreview.swift#L57) |

### status

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `status.correction` | En correction | Being corrected | [TournamentsView L529](../../ios/BCR/Screens/TournamentsView.swift#L529) |
| `status.correction.long` | Résultat en cours de correction à la source. | This result is being corrected at the source. | [TournamentsView L584](../../ios/BCR/Screens/TournamentsView.swift#L584) |
| `status.noresult` | Pas encore de résultat | No result yet | [TournamentsView L530](../../ios/BCR/Screens/TournamentsView.swift#L530) |
| `status.special` | Statut particulier | Special status | [TournamentsView L531](../../ios/BCR/Screens/TournamentsView.swift#L531) |
| `status.validated` | Validé | Validated | [TournamentsView L528](../../ios/BCR/Screens/TournamentsView.swift#L528) |

### tab

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `tab.controls` | Composants | Components | [StyleGuide L10](../../ios/BCR/Preview/StyleGuide.swift#L10) |
| `tab.home` | Accueil | Home | [RootView L201](../../ios/BCR/App/RootView.swift#L201) |
| `tab.identity` | Identité | Identity | [StyleGuide L9](../../ios/BCR/Preview/StyleGuide.swift#L9) |
| `tab.me` | Ma fiche | My profile | [RootView L273](../../ios/BCR/App/RootView.swift#L273) |
| `tab.more` | Plus | More | [RootView L205](../../ios/BCR/App/RootView.swift#L205) |
| `tab.rankings` | Classements | Rankings | [RootView L202](../../ios/BCR/App/RootView.swift#L202) |
| `tab.states` | États | States | [StyleGuide L11](../../ios/BCR/Preview/StyleGuide.swift#L11) |
| `tab.tournaments` | Tournois | Tournaments | [RootView L204](../../ios/BCR/App/RootView.swift#L204) |

### timeline

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `timeline.empty.message` | Les matchs validés et l'évolution de la cote apparaîtront ici. | Validated matches and rating changes will appear here. | [PlayersView L312](../../ios/BCR/Screens/PlayersView.swift#L312) |
| `timeline.empty.title` | Aucun match validé | No validated matches | [PlayersView L311](../../ios/BCR/Screens/PlayersView.swift#L311) |
| `timeline.loss` | D | L | [PlayersView L958](../../ios/BCR/Screens/PlayersView.swift#L958) |
| `timeline.openTournament` | Ouvrir la fiche du tournoi | Open tournament details | [PlayersView L1092](../../ios/BCR/Screens/PlayersView.swift#L1092) |
| `timeline.record %lld %lld` | %1$lld V · %2$lld D | %1$lld W · %2$lld L | — |
| `timeline.tab` | Matchs | Matches | [PlayersView L350](../../ios/BCR/Screens/PlayersView.swift#L350) |
| `timeline.title` | Chronologie | Timeline | — |
| `timeline.tournament` | Tournoi | Tournament | [HeadToHeadView L256](../../ios/BCR/Screens/HeadToHeadView.swift#L256) |
| `timeline.win` | V | W | [PlayersView L958](../../ios/BCR/Screens/PlayersView.swift#L958) |

### type

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `type.body` | Texte | Body | [IdentityPreview L60](../../ios/BCR/Preview/IdentityPreview.swift#L60) |
| `type.display` | Titre | Title | [IdentityPreview L58](../../ios/BCR/Preview/IdentityPreview.swift#L58) |
| `type.figures` | Chiffres | Numbers | [IdentityPreview L62](../../ios/BCR/Preview/IdentityPreview.swift#L62) |

### week

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `week.effect.a11y %@ %@ %@` | Cote en %1$@ : %2$@ avant la semaine, %3$@ après | %1$@ rating: %2$@ before the week, %3$@ after | — |

### welcome

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `welcome.back` | Retour | Back | [WelcomeViews L245](../../ios/BCR/Screens/WelcomeViews.swift#L245) |
| `welcome.body` | Choisis comment tu utilises BCR. Chaque mode donne accès à des fonctions un peu différentes. | Choose how you use BCR. Each mode unlocks slightly different features. | [WelcomeViews L226](../../ios/BCR/Screens/WelcomeViews.swift#L226) |
| `welcome.footer` | Tu pourras changer de mode dans Réglages. | You can switch modes later in Settings. | [WelcomeViews L255](../../ios/BCR/Screens/WelcomeViews.swift#L255) |
| `welcome.guest` | Invité | Guest | [WelcomeViews L249](../../ios/BCR/Screens/WelcomeViews.swift#L249) |
| `welcome.guest.detail` | Classements, tournois et fiches des joueurs, sans compte. | Rankings, tournaments and player profiles, no account. | [WelcomeViews L249](../../ios/BCR/Screens/WelcomeViews.swift#L249) |
| `welcome.language` | Choisis ta langue | Choose your language | [WelcomeViews L156](../../ios/BCR/Screens/WelcomeViews.swift#L156) |
| `welcome.language.hint` | Tu peux changer la langue dans Réglages. | You can change your language in Settings. | [WelcomeViews L181](../../ios/BCR/Screens/WelcomeViews.swift#L181) |
| `welcome.title` | Bienvenue | Welcome | [WelcomeViews L221](../../ios/BCR/Screens/WelcomeViews.swift#L221) |
| `welcome.use` | Utiliser ce mode | Use this mode | [WelcomeViews L387](../../ios/BCR/Screens/WelcomeViews.swift#L387) |
## Widgets · 8 clés

[Fichier français](../../ios/BCRWidgets/fr.lproj/Localizable.strings) · [Fichier anglais](../../ios/BCRWidgets/en.lproj/Localizable.strings)


### widget

| Clé iPhone | Français | English | Repère Swift |
|---|---|---|---|
| `widget.bcr` | Mon classement BCR | My BCR ranking | [BCRWidgets L27](../../ios/BCRWidgets/BCRWidgets.swift#L27) |
| `widget.bcr.detail` | Ton rang, ta cote et ta progression par discipline. | Your rank, rating and progress by discipline. | [BCRWidgets L28](../../ios/BCRWidgets/BCRWidgets.swift#L28) |
| `widget.canada` | Mes points au Canada | My Canadian points | [BCRWidgets L27](../../ios/BCRWidgets/BCRWidgets.swift#L27) |
| `widget.canada.detail` | Tes rangs et points publiés par Badminton Canada. | Your rankings and points published by Badminton Canada. | [BCRWidgets L28](../../ios/BCRWidgets/BCRWidgets.swift#L28) |
| `widget.connect` | Ouvre BCR et associe ta fiche de joueur. | Open BCR and link your player profile. | [BCRWidgets L99](../../ios/BCRWidgets/BCRWidgets.swift#L99) |
| `widget.empty` | Aucun classement publié pour ta fiche. | No published ranking for your profile yet. | [BCRWidgets L99](../../ios/BCRWidgets/BCRWidgets.swift#L99) |
| `widget.points %@` | %@ pts | %@ pts | — |
| `widget.rating %@` | Cote %@ | Rating %@ | — |
