# Bavard : messagerie famille et amis

Appli web installable (PWA) façon WhatsApp : discussions à deux et groupes, photos, messages vocaux,
accusés de lecture ✓ / ✓✓ bleus, « en ligne », « vu à… », « en train d'écrire… ».

## Essayer tout de suite
Ouvre `index.html` dans un navigateur : sans clés Supabase, l'appli tourne en **mode démo**.

## La mettre en service (environ 15 min)

1. **Supabase** : crée un projet neuf sur supabase.com (région Paris).
   - *SQL Editor* > *New query* : colle tout `schema.sql`, puis *Run*.
   - *Authentication* > *Sign In / Providers* > *Email* : désactive **Confirm email**.
   - *Project Settings* > *API* : copie l'**URL** et la clé **anon / publishable**.
2. **index.html** : colle ces deux valeurs dans `CONFIG`, tout en haut du script.
3. **Hébergement** : envoie les 5 fichiers (`index.html`, `manifest.webmanifest`, `sw.js`,
   `icon-512.png`, et ce README si tu veux) dans un dépôt GitHub, puis active *Settings* > *Pages*.
4. **Sur iPhone** : ouvre l'adresse dans Safari, puis *Partager* > *Sur l'écran d'accueil*.

## Utilisation
- Chacun crée un compte avec un **pseudo**. On trouve quelqu'un par son pseudo, ou par son numéro
  s'il l'a ajouté dans son profil (le numéro reste invisible pour les autres).
- Bouton vert : nouvelle discussion ou nouveau groupe. Toucher le nom du groupe pour le renommer ou ajouter des gens.

## Limites de la V1
- Notifications seulement quand l'appli est ouverte en arrière-plan (les vraies notifications push sont la prochaine étape).
- Pas encore de suppression ou de réponse à un message.
