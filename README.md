# Luanti-client-mod-all-in-one

Un client side mod Luanti (CSM) tout en un :

1. **Traduction du chat** : les messages reçus qui ne sont pas dans la langue du
   client s'affichent dans une fenêtre déplaçable où **chaque mot est cliquable** :
   un clic affiche sa traduction. Une petite case d'écriture rapide avec un bouton
   **avion en papier ✈** permet de traduire/envoyer un message vite fait.
2. **Calque de construction** : enregistre une construction existante puis affiche
   un « calque » (waypoints + HUD) pour la reconstruire en survie. Le calque
   disparaît au fur et à mesure que les bons blocs sont posés.

## Installation

1. Dans `minetest.conf` (menu → Tout modifier, ou `$path_user/minetest.conf`) :

   ```
   enable_client_modding = true
   ```

2. Copier ce dépôt dans `clientmods/all_in_one` :

   ```
   ~/.minetest/clientmods/all_in_one/   (contient mod.conf, init.lua, ...)
   ```

3. Dans `~/.minetest/clientmods/mods.conf` :

   ```
   load_mod_all_in_one = true
   ```

4. Redémarrer le client et se connecter à un serveur qui autorise les CSM
   (certains serveurs restreignent les CSM via `csm_restriction_flags`).

> Testé avec l'API client 5.6+ (`core.*`). Nécessite Luanti ≥ 5.6.

## Traduction du chat

- `/trad` : ouvre/ferme la fenêtre de traduction du chat.
  - Les derniers messages s'y affichent, **chaque mot est un bouton** : clique sur
    un mot pour voir/ajouter sa traduction.
  - `<` `>` `^` `v` : déplacent la fenêtre (position mémorisée).
  - Les messages dont la langue ne correspond pas à la langue du client
    (menu → langue) sont marqués `[?]`.
- Case en bas + bouton **✈ (envoyer)** : envoie le message tapé, traduit mot à mot
  vers la langue de sortie si le lexique le permet (`/trad out` active/désactive ;
  langue réglable avec `aio_out_lang = en` dans `minetest.conf`).
- `/trad add <mot> = <traduction>` : ajoute un mot au lexique personnel
  (sauvegardé, persistant).
- `/trad off` : ferme la fenêtre.

### Important : pas de traduction en ligne

Un CSM n'a **aucun accès réseau** (l'API HTTP de Luanti est réservée aux mods
serveur). La traduction utilise donc un **lexique local** embarqué
(`phrasebook.lua`, quelques centaines de mots courants EN/ES/DE/IT → FR et
FR → EN, etc.) que tu peux enrichir en jeu (`/trad add ...`) ou directement dans
le fichier. Le format est :

```lua
[cible][mot_étranger] = traduction   -- ex : ["fr"]["hello"] = "bonjour"
```

`cible` = langue sélectionnée dans le menu (détection via `core.get_language()`) ;
la langue du message entrant est devinée par mots courants.

## Calque de construction (reconstruire en survie)

Un CSM ne peut pas poser de blocs à ta place : le calque est un **guide visuel**.
Il montre où poser quoi, et se vide quand les bons blocs sont posés.

- `/calque pos1` puis `/calque pos2` : définit les deux coins de la zone à
  enregistrer (le bloc que tu **vises** avec la souris).
- `/calque save <nom>` : enregistre la construction (bloc par bloc, persistant).
- `/calque list` : liste des calques enregistrés.
- `/calque load <nom>` : recharge le calque, origine = bloc visé.
- `/calque ici` : remet l'origine sur ta position.
- `/calque info` : état du calque actif.
- `/calque off` : retire le calque.
- `/calque del <nom>` : supprime un calque enregistré.

Pendant la reconstruction, un HUD affiche la progression
(`Calque 'maison' : 42/300 | reste 258 | prochain : cobblestone`) et des waypoints
marquent les **blocs manquants les plus proches** (limite réglable :
`aio_calque_waypoints = 24`). Un bloc marqué disparaît du calque dès que le bon
bloc est posé à cet endroit ; quand tout est posé, le calque se retire tout seul.

Réglages (`minetest.conf`) :

| Setting                 | Défaut  | Rôle                                        |
| ----------------------- | ------- | ------------------------------------------- |
| `aio_replace_chat`      | `false` | masquer le chat natif (tout passe par la fenêtre traduisible) |
| `aio_out_lang`          | `en`    | langue de sortie des messages envoyés       |
| `aio_trad_out`          | `false` | traduction automatique des messages sortants|
| `aio_calque_max`        | `65536` | volume max d'une zone à enregistrer (nœuds) |
| `aio_calque_waypoints`  | `24`    | nb max de waypoints affichés simultanément  |

## Limites connues

- Traduction **hors-ligne** : la qualité dépend du lexique (pas de service en ligne
  possible depuis un CSM).
- Le serveur peut interdire certaines fonctions CSM (`chat_messages`,
  `lookup_nodes`) : le mod le détecte et se désactive proprement.
- Les textures ne peuvent pas être fournies par un CSM : l'interface utilise des
  caractères Unicode (✈, `<`, `>`...).
