# Lamas Hub (iOS)

Super-appli native qui regroupe les applis Lamas : une connexion SSO globale, un module natif par sous-appli, des widgets, des raccourcis Siri et des contrôles.

- `Sources/Hub` : coquille (accueil, auth globale, raccourcis). `Modules/<Appli>` : une sous-appli. `Shared` : catalogue `SubApp`, client HTTP, thème, intents (communs à l'appli et au widget). `Widget` : extension unique (lanceur, widgets des modules, contrôle).
- Ajouter une sous-appli : entrée dans `SubApp.all` et `SubAppEnum` (Shared/Hub.swift), écran racine dans `SubApp.root` (Sources/Hub/HubApp.swift), module dans `Modules/`, contenu derrière `SessionGate`.
- Liens : `lamas://<id>` ouvre une sous-appli.
- Build : GitHub Actions (XcodeGen, sans signature, SideStore re-signe) ; publie `source.json` sur la release `latest`, reprise par `lamas-ios/apps.txt`.
- Widgets et Live Activities pour toutes les sous-applis (`Shared/LamasKit.swift`, `Widget/LamasWidget.swift`) : le widget « Appli Lamas » affiche le JSON de `GET <serveur>/api/hub/widget?taille=…&vue=…`, les Live Activities suivent `GET <serveur>/api/hub/activites` (synchro au premier plan, en arrière-plan quand iOS le permet, et via la clé `activite` des réponses d'action des écrans distants). Format détaillé en tête de `LamasKit.swift`. Pas de push (compte gratuit) : les comptes à rebours `fin` avancent seuls.
- Applis distantes fluides : briques natives `grille`, `conversations`, `galerie`, `entete`, `pilules`, `infos`, écran `fil` (discussion en direct) et `onglets` dans hub.json — format en tête de `Modules/Remote/RemoteNative.swift`.
