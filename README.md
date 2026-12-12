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

### Mode AUTO : le calque se reconstruit tout seul (survie)

Nécessite le mod serveur compagnon `all_in_one_server/` (voir plus bas).

- `/calque auto` : active/désactive le mode automatique (le HUD affiche `AUTO`).
- En mode AUTO, le calque demande au serveur de poser, **un bloc à la fois**, le
  bloc manquant le plus proche. Le serveur vérifie dans **ton inventaire réel** :
  si tu possèdes l'objet, il le retire et pose le bloc (avec vérification de
  protection et de distance ≤ 25 nœuds, max 3 blocs/seconde).
- Si l'objet est absent de ton inventaire, le serveur le signale et le CSM met
  ce type de bloc en pause pour la session (les autres continuent) et te dit ce
  qu'il te manque. Au-delà de 3 essais infructueux sur un même bloc, il passe
  au suivant.
- Éteins le mode avec `/calque auto` à tout moment ; le calque manuel reste
  fonctionnel (tu peux poser les blocs toi-même pendant que l'auto tourne).

### Mod serveur compagnon `all_in_one_server`

À installer **sur le serveur** (dossier `mods/` du monde ou du jeu +
`load_mod_all_in_one_server = true` dans world.mt / mods.conf). Il n'a besoin
d'aucun privilège particulier : il utilise les mod channels pour parler au CSM
et l'inventaire standard du joueur. Sans ce mod, tout le reste du CSM fonctionne
normalement, seul le mode AUTO est inactif.

Réglages (`minetest.conf`) :

| Setting                 | Défaut  | Rôle                                        |
| ----------------------- | ------- | ------------------------------------------- |
| `aio_replace_chat`      | `false` | masquer le chat natif (tout passe par la fenêtre traduisible) |
| `aio_out_lang`          | `en`    | langue de sortie des messages envoyés       |
| `aio_trad_out`          | `false` | traduction automatique des messages sortants|
| `aio_calque_max`        | `65536` | volume max d'une zone à enregistrer (nœuds) |
| `aio_calque_waypoints`  | `24`    | nb max de waypoints affichés simultanément  |

## Peut-on brancher une vraie traduction en ligne ? (Termux, etc.)

Non côté client : un CSM tourne dans la VM Lua **sandboxée** de Luanti — pas de
`os.execute`, pas de sockets, pas d'HTTP, pas de lancement d'application externe
(Termux ou autre). Il n'existe aucun mécanisme d'IPC entre un CSM et le reste du
téléphone/PC.

En revanche, il existe une vraie passerelle : **si tu joues sur ton propre
serveur** (par exemple un serveur Luanti lancé dans Termux), un mod **serveur**
peut avoir l'API HTTP (`secure.trusted_mods = mon_relay`) et relayer les textes
vers un service de traduction, puis renvoyer les résultats au CSM via les mod
channels (le même mécanisme que le mode AUTO du calque). C'est le mod serveur
décidé ci-dessus qui pose les bases ; un relais de traduction pourrait être
ajouté dans `all_in_one_server/`.

## Limites connues

- Traduction **hors-ligne** : la qualité dépend du lexique (pas de service en ligne
  possible depuis un CSM).
- Le serveur peut interdire certaines fonctions CSM (`chat_messages`,
  `lookup_nodes`) : le mod le détecte et se désactive proprement.
- Les textures ne peuvent pas être fournies par un CSM : l'interface utilise des
  caractères Unicode (✈, `<`, `>`...).
