# Souffleur

Téléprompteur pour macOS : le texte s'affiche juste sous la caméra (ou dans une fenêtre flottante) pour lire en gardant le regard vers vos interlocuteurs pendant une visio. Le souffleur est exclu des captures et partages d'écran.

## Fonctions

- Bandeau sous la caméra ou fenêtre flottante déplaçable / redimensionnable, au-dessus de tout (Bureaux et plein écran inclus)
- Invisible en partage d'écran et captures (`NSWindow.sharingType = .none`) — à vérifier avec votre logiciel de visio
- Défilement automatique à vitesse réglable, pause au survol, clic = lecture / pause, défilement manuel au trackpad
- Défilement à la voix : le texte n'avance que quand vous parlez (seuil réglable)
- Repères : une ligne qui commence par `# ` devient un chapitre
- Taille, interligne, couleur du texte, opacité du fond, mode miroir
- Texte enregistré automatiquement, import / export `.txt` / `.md`

## Raccourcis (globaux)

| Raccourci | Action |
|---|---|
| ⌃⌥ Espace | Lecture / pause |
| ⌃⌥ ↑ / ↓ | Plus vite / moins vite |
| ⌃⌥ → / ← | Repère suivant / précédent |
| Maj + molette | Repère suivant / précédent |
| ⌃⌥ R | Retour au début |
| ⌃⌥ V | Contrôle vocal on/off |
| ⌃⌥ H | Afficher / masquer le souffleur |
| ⌃⌥ E | Texte et réglages |

## Compiler

Nécessite macOS 14+ et les Command Line Tools (Swift 5.9+).

```bash
./build.sh
```

Crée `Souffleur.app` dans ce dossier (signature ad hoc). Pour l'installer : copier dans `/Applications`.

Pour les tests, `SOUFFLEUR_VISIBLE_IN_CAPTURE=1 ./Souffleur.app/Contents/MacOS/Souffleur` rend les fenêtres visibles en capture.
