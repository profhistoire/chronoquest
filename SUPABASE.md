# Configurer le stockage Supabase

L’application enregistre dans `student_responses` les résultats des mini-jeux et les résultats saisis par l’enseignant. Les réponses détaillées sont conservées dans `answers` au format JSONB. Chaque envoi crée une ligne, avec sa date de réception.

## Mise en place

1. Crée un projet sur [Supabase](https://supabase.com/).
2. Dans **SQL Editor**, vérifie que l’adresse de connexion de l’administratrice à la fin de [`supabase-setup.sql`](./supabase-setup.sql) est bien celle de son compte Supabase, puis exécute le script. Pour un projet déjà configuré, réexécute-le après une mise à jour afin d’ajouter les nouvelles colonnes, d’actualiser le catalogue des attendus et de mettre à jour le carnet d’évaluation. Il complète le schéma sans supprimer les tables ni les résultats existants.
3. Dans les paramètres API du projet, copie l’URL du projet et sa clé publique `anon`/publishable.
4. Remplace les deux valeurs d’exemple dans [`supabase-config.js`](./supabase-config.js).
5. Dans **Authentication → Users**, crée le compte administrateur avec la même adresse que dans le script.
6. Dans **Authentication → Settings**, désactive les inscriptions publiques. Dans **Authentication → Users**, invite ou crée ensuite un compte Supabase pour chaque élève avec son adresse scolaire. Fais définir à chaque élève son mot de passe ChronoQuest via une invitation si possible; ne lui demande pas son mot de passe scolaire. Supabase ne vérifie pas automatiquement le mot de passe du compte scolaire, sauf si un fournisseur d’identité de l’école a été spécifiquement configuré.
7. Après avoir choisi l’adresse HTTPS de publication, ajoute-la dans **Authentication → URL Configuration → Redirect URLs**. Le lien de réinitialisation redirige vers la page d’accueil du Hub; cette URL doit être autorisée par Supabase.
8. Publie `index.html`, `games.json`, `supabase-config.js`, `evaluation_c2.htm`, `jeux/capsurlolympe.html` et les autres fichiers des jeux ensemble sur un hébergement web HTTPS. Pour ChronoRomain, conserve `indexchiffresromains.html` à la racine.
9. Connecte-toi comme administratrice et importe la liste dans **Liste des Élèves**. Le collage Excel attend les colonnes `Nom, Prénom, Classe, E-mail`; le fichier Excel/CSV accepte `email, nom, classe`. L’e-mail scolaire est nécessaire pour rattacher le compte élève et ses résultats.
10. Dans Supabase, ouvre **Table Editor → student_responses** pour consulter les résultats et **hub_games** pour consulter les missions.

Dans **Espace enseignant**, l’administratrice peut créer des comptes collègues et gérer leurs matières autorisées. Les enseignants peuvent ajouter, modifier, publier/masquer et supprimer leurs missions autorisées, avec une URL ou du code HTML/JavaScript, une description, des classes ciblées et un moment clé/thème. La liste de gestion indique l’adresse du professeur qui a ajouté chaque mission et sa date; les anciennes missions sans métadonnées sont identifiées comme telles. Les professeurs ne voient que les élèves qui leur sont attribués, et uniquement les résultats de leurs matières autorisées; l’administratrice conserve l’accès complet. Les missions masquées ne sont pas accessibles aux élèves; les missions publiées sont filtrées par classe. Le Hub garde une copie locale et retente de synchroniser les modifications en attente au prochain accès enseignant.

## Catalogue de jeux, exercices et réponses

Le Hub lit [`games.json`](./games.json) pour afficher les jeux dans l’espace élève. Chaque entrée précise un `id`, un `title`, une `description`, une matière (`histoire`, `geographie` ou `sciences_economiques`), un thème/moment clé et soit un `folder` contenant `index.html`, soit un `file` relatif à la racine du Hub. Ces valeurs définissent le classement initial des jeux intégrés; un reclassement effectué dans le QG enseignant est sauvegardé dans `hub_games` et prend alors le dessus. ChronoRomain est conservé à la racine sous son nom de fichier actuel. Le bouton de chaque carte ouvre le jeu dans l’iframe du Hub : l’élève reste dans sa session, et le Hub peut recevoir les résultats transmis par le jeu.

Le script ajoute les tables suivantes pour une architecture commune à différents types de jeux :

- `hub_games` : catalogue des jeux. Les colonnes `description`, `game_type`, `subject`, `topic`, `assessment_expectations`, `classrooms` et `is_hidden` enregistrent notamment la description, le classement, les micro-attendus évalués, le ciblage de classe et l’état de publication. Les catégories initiales des jeux intégrés se règlent dans `games.json`, puis peuvent être remplacées depuis le QG.
- `hub_game_attributions` : auteur et date d’ajout des missions personnalisées. La table est lisible uniquement par les enseignants autorisés pour la matière; les élèves n’accèdent pas aux adresses e-mail des professeurs. Les missions existantes avant la mise à jour n’ont pas d’auteur historique inventé.
- `hub_teacher_access` : accès des enseignants, nom affiché, matières autorisées et rôle administrateur.
- `hub_teacher_students` : élèves attribués à chaque professeur; l’administratrice peut gérer ces attributions depuis **Table Editor**.
- `game_exercises` : exercices liés à un jeu, avec leur niveau, leur consigne et leurs données propres au format JSONB dans `content`.
- `student_answers` : une réponse par enregistrement, liée au compte Supabase (`user_id`), au jeu et à l’exercice; `student_response` contient les détails JSONB et `score` le score entier.
- `assessment_expectations` : catalogue des attendus rattachés à une matière, un moment clé/thème et un critère C1–C4. En Histoire, les savoirs et attendus de 1re secondaire du référentiel FHGES 2022 sont proposés pour les cinq moments clés.
- `student_assessment_events` : historique append-only des niveaux, scores et missions à chaque tentative, ainsi que des corrections manuelles.
- `hub_assessment_settings` : réglage partagé entre la moyenne, la dernière tentative et la meilleure note.

## Carnet d’évaluation par critères

Dans l’éditeur de mission, l’enseignant choisit les micro-attendus réellement évalués pour la matière et le moment clé/thème sélectionnés. À chaque nouveau résultat, Supabase conserve séparément le pourcentage de C1, C2, C3 et C4, puis l’associe aux micro-attendus cochés dans le même critère; si le jeu ne transmet pas de pourcentage par critère, le pourcentage global du jeu est utilisé. Les attendus transversaux sélectionnés sont enregistrés avec leur critère eux aussi. La synthèse calcule la moyenne des résultats disponibles pour chaque critère et chaque micro-attendu, sans moyenne globale entre C1–C4. Les pourcentages sont convertis en niveaux A (≥ 90 %), B (≥ 75 %), C (≥ 60 %) et D (< 60 %). Le carnet enseignant propose chaque matière et ses moments clés/thèmes; il évolue à mesure que de nouveaux résultats sont enregistrés. L’élève voit sa grille et le détail des scores par jeu; l’enseignant peut consulter une classe ou un élève. Une correction manuelle historisée prévaut sur la moyenne. Les anciens résultats restent intacts et ne sont pas convertis en micro-attendus. La couleur de bulletin en histoire reste désactivée en attendant une matrice officielle complète.

Pour les cinq moments d’Histoire de 1re secondaire, les savoirs, attendus de savoir-faire et attendus de compétences reprennent le référentiel FHGES 2022 (pp. 60–62). Les regroupements C1–C4 servent à la grille d’évaluation de ChronoQuest et ne remplacent pas les catégories du référentiel.

Les exercices sont lisibles par les utilisateurs anonymes et authentifiés; seuls les comptes enseignants autorisés peuvent les créer, modifier ou supprimer. Un élève authentifié peut enregistrer et consulter uniquement ses réponses. La politique de sauvegarde vérifie également que l’exercice appartient au jeu indiqué. Les réponses et résultats consultés par les professeurs sont limités à leurs élèves attribués et à leurs matières autorisées.

Comme la lecture de `game_exercises` est publique, ne place pas de corrigé confidentiel ou de réponse attendue secrète dans `content`. De même, un score envoyé directement par un jeu dans le navigateur peut être falsifié; un score nécessitant une garantie devra être calculé ou vérifié côté serveur.

Ces nouvelles tables fournissent le schéma et les permissions, mais les jeux et le code du Hub existants utilisent encore `student_responses`. Pour que les jeux écrivent dans `student_answers` ou chargent les exercices depuis `game_exercises`, leur code devra être adapté à ce nouveau format.

La clé publique `anon` est destinée à être utilisée dans le navigateur. Les comptes élèves authentifiés ne voient que les missions publiées pour leur classe. La gestion des missions, l’import de la liste et les accès enseignants sont contrôlés par les règles RLS. **N’utilise jamais la clé `service_role` ou une clé secrète dans le code navigateur.**

## Réinitialisation enseignant des mots de passe

L’onglet **Réinitialisation des mots de passe** contient un formulaire pour choisir un élève qui t’est attribué et définir un mot de passe provisoire d’au moins 12 caractères. Le bouton **Générer un mot de passe** crée un mot de passe aléatoire individuel de 20 caractères; tu peux aussi en saisir un manuellement. Le formulaire appelle `supabase.functions.invoke('reset-student-password')`. La fonction serveur [index.ts](./supabase/functions/reset-student-password/index.ts) revérifie la session, le rôle enseignant et l’attribution de l’élève avant d’utiliser `auth.admin.updateUserById`. Le mot de passe n’est pas écrit dans les journaux ni renvoyé par la fonction.

N’utilise pas un mot de passe commun à toute la classe : chaque élève doit avoir un mot de passe différent. Transmets le mot de passe généré par un canal privé et demande à l’élève de le remplacer.

L’API Admin et la clé `SUPABASE_SERVICE_ROLE_KEY` ne doivent jamais être utilisées dans le navigateur. Les fonctions serveur exigent les secrets `SUPABASE_URL`, `SUPABASE_ANON_KEY` et `SUPABASE_SERVICE_ROLE_KEY`; configure-les dans **Supabase → Edge Functions → Secrets**. Ne colle pas la clé service-role dans un fichier du site, dans le code HTML/JS client ou dans le dépôt Git.

Pour déployer la fonction avec Supabase CLI, depuis le dossier du Hub :

```powershell
supabase login
supabase link --project-ref dpmbygacgygczrnvozjb
supabase functions deploy reset-student-password
supabase functions deploy create-hub-teacher
```

La création des collègues depuis l’onglet **Administration** appelle `create-hub-teacher`. Cette fonction revérifie le rôle administrateur et crée le compte Auth ainsi que ses matières autorisées sans exposer la clé service-role au navigateur.

Le mot de passe provisoire ne s’expire pas automatiquement. Transmets-le à l’élève par un canal privé et demande-lui de le remplacer.

### Dépannage des e-mails de réinitialisation

Le bouton « Mot de passe oublié ? » appelle bien `resetPasswordForEmail` de Supabase Auth. Toutefois, l’envoi dépend de la configuration e-mail du projet Supabase et ne peut pas être vérifié depuis le code du Hub.

Le SMTP fourni par défaut par Supabase est réservé aux essais : il n’envoie qu’aux adresses autorisées de l’équipe du projet et limite actuellement l’envoi à environ 2 messages par heure. Les élèves ne recevront donc généralement pas de message tant qu’un SMTP personnalisé n’est pas configuré.

Pour utiliser un compte Gmail, active d’abord la validation en deux étapes de ce compte, puis crée un **mot de passe d’application** dans les paramètres de sécurité Google. Dans **Supabase → Authentication → SMTP Settings**, active le SMTP personnalisé et renseigne :

- Hôte : `smtp.gmail.com`
- Port : `465` avec SSL/TLS, ou `587` avec STARTTLS (selon les options proposées par Supabase)
- Nom d’utilisateur : l’adresse Gmail complète
- Mot de passe : le mot de passe d’application Google, pas le mot de passe normal du compte
- Adresse d’expéditeur : cette même adresse Gmail; nom d’expéditeur suggéré : `ChronoQuest`

Ne place jamais le mot de passe d’application dans le code ou dans le dépôt Git. Si Google Workspace ou les paramètres de sécurité du compte interdisent les mots de passe d’application, utilise un autre fournisseur SMTP pris en charge. Consulte aussi **Authentication → Rate Limits** si plusieurs demandes ont été faites.

Vérifie ensuite que l’adresse exacte de l’élève existe dans **Authentication → Users**, que l’adresse HTTPS du Hub figure dans **Authentication → URL Configuration → Redirect URLs**, et demande à l’élève de contrôler les courriers indésirables. Le Hub masque volontairement si un compte existe : un message de succès ne garantit donc pas qu’un e-mail a été délivré. En cas d’erreur affichée, consulte également les journaux Auth du projet Supabase.

Le Hub renvoie le lien à l’adresse de la page actuellement ouverte, sans ses paramètres temporaires. Pour GitHub Pages, autorise donc l’adresse publiée exacte, par exemple `https://profhistoire.github.io/chronoquest/`. À l’ouverture d’un lien valide, l’application affiche directement le formulaire de nouveau mot de passe; après l’enregistrement, elle ferme la session et revient à la connexion élève. Si le lien a expiré, l’élève peut revenir à la connexion et en demander un nouveau.

Le formulaire enseignant **Réinitialiser le mot de passe d’un élève** ne déclenche pas l’envoi d’un e-mail : il applique un mot de passe provisoire saisi par l’enseignant via la fonction `reset-student-password`. Si ce bouton échoue, vérifie que cette fonction est déployée avec les trois secrets indiqués ci-dessus, que l’enseignant est autorisé et que l’élève lui est attribué.

## Format des réponses des mini-jeux

À la fin d’un jeu, transmets le score et les réponses avec `postMessage` :

```js
parent.postMessage({
  type: "chronoquest-result",
  score: 16,
  maxScore: 20,
  competencies: {
    C1: 80,
    C2: 75,
    C3: 90,
    C4: 85
  },
  answers: [
    { question: "q1", answer: "Réponse de l’élève" },
    { question: "q2", answer: "Autre réponse" }
  ]
}, "*");
```

`answers` accepte un objet ou un tableau JSON jusqu’à 20 Ko. Si un jeu ne transmet pas `answers`, le score est quand même enregistré et ce champ reste vide. Les résultats saisis manuellement par l’enseignant sont enregistrés avec `source = teacher` et sans réponses détaillées.

Dans l’ancien **Détective Doc** ([`jeux/index.html`](./jeux/index.html)), le bouton « Enregistrer mes résultats » transmet le score et les réponses au Hub. **Détective Doc — Évaluation C2** ([`evaluation_c2.htm`](./evaluation_c2.htm)) transmet automatiquement la note finale sur 27, les résultats des trois critères et les réponses par document à la fin du parcours. Les deux jeux utilisent `postMessage` : le Hub utilise la session élève déjà authentifiée pour renseigner `student_id` dans `student_responses`; les jeux ne se connectent pas directement à Supabase. L’enregistrement fonctionne lorsque le jeu est lancé depuis l’espace élève du Hub, pas lorsqu’on ouvre son fichier seul. L’aperçu enseignant refuse la sauvegarde.

**Trace ou Travail ?** ([`identification_trace_travail.htm`](./identification_trace_travail.htm)) est également proposé dans le catalogue `games.json`. À la fin du mode test, il envoie la note sur 6 et les choix détaillés au Hub, puis affiche la confirmation seulement après l’accusé de réception de Supabase. Le mode entraînement n’enregistre pas de résultat.

**Les Mystères de l’Olympe** ([`jeux/capsurlolympe.html`](./jeux/capsurlolympe.html)) est répertorié dans `games.json`. À la fin du parcours, il envoie automatiquement au Hub le score sur 30, les scores des étapes et les critères de la grille; le Hub associe le résultat au compte de l’élève connecté et l’enregistre dans `student_responses`. L’élève doit lancer le jeu depuis l’espace élève du Hub pour que ce résultat soit partagé. Ouvert directement, le jeu ne conserve les résultats que dans le navigateur utilisé; il ne synchronise pas les appareils.

Les quatre compétences sont enregistrées sous les clés `C1`, `C2`, `C3` et `C4`, avec des valeurs de 0 à 100. Les anciens jeux qui envoient encore `observation`, `analyse` et `comprehension` sont acceptés temporairement et convertis en `C1`, `C2` et `C3`; `C4` restera vide jusqu’à ce que le jeu la transmette.

ChronoRomain transmet chaque réponse au Hub avec `postMessage`. Le Hub associe l’élève déjà connecté (adresse e-mail, nom et classe) et insère une ligne dans `student_responses` pour chaque question. Le champ `answers` contient le niveau, la question, la réponse de l’élève, la bonne réponse et l’indication de réussite. Il faut lancer ChronoRomain depuis le Hub pour que les réponses soient enregistrées.

## Connexion élève et confidentialité

Chaque élève se connecte avec son compte Supabase (adresse scolaire + mot de passe ChronoQuest). Il ne suffit plus de saisir une adresse. Les comptes élèves doivent être créés dans **Authentication → Users**; n’active pas l’inscription publique. Importe la liste officielle depuis l’espace enseignant afin que Supabase puisse vérifier l’adresse et fournir le nom et la classe.

Si un élève oublie son mot de passe, il saisit son adresse sur la page d’accueil puis clique **Mot de passe oublié ?**. Supabase lui envoie un lien de réinitialisation. En l’ouvrant depuis le site publié, il pourra choisir et confirmer un nouveau mot de passe. L’adresse de publication doit être ajoutée dans **Authentication → URL Configuration → Redirect URLs**; cette fonction ne marche pas quand on ouvre le fichier HTML directement (`file://`).

Le Hub n’affiche l’espace élève qu’après la connexion d’un compte autorisé; l’espace et les onglets enseignant nécessitent en plus une vérification par `is_hub_teacher()`. Cela protège la navigation dans l’application, mais pas les fichiers HTML/JavaScript statiques ni les jeux publiés à des URL publiques. Pour rendre ces fichiers eux-mêmes privés, configure aussi une authentification côté hébergement ou serveur. Les règles RLS protègent les données Supabase, pas les fichiers statiques.

La sécurité est appliquée par les politiques RLS de Supabase : un élève ne peut lire que les lignes de `student_responses` dont `student_id` correspond à son propre compte. Un élève ne peut enregistrer que ses propres réponses, avec l’adresse de sa session authentifiée. Un professeur ne peut lire que les élèves qui lui sont attribués dans `hub_teacher_students`, ainsi que leurs réponses, résultats et évaluations; les droits par matière s’appliquent en plus aux résultats. L’administratrice conserve l’accès complet. Les accès anonymes aux réponses sont retirés. Les anciens élèves et résultats ne sont attribués à aucun professeur lors de la mise à jour SQL : ils restent visibles par l’administratrice jusqu’à leur attribution.

Après avoir réexécuté `supabase-setup.sql`, les nouvelles importations faites par un professeur lui attribuent automatiquement les élèves qui ne sont pas encore enregistrés. Pour attribuer les élèves existants, connecte-toi avec le compte administrateur, puis ouvre **Table Editor → hub_teacher_students** et ajoute une ligne par attribution avec l’adresse du professeur (`teacher_email`) et celle de l’élève (`student_email`). Les adresses doivent déjà exister dans `hub_teacher_access` et `student_roster`. Un professeur ne peut pas s’attribuer lui-même un élève déjà enregistré ou attribué à un collègue.

La barre **MODE TEST** et ses vues **Élève** / **Enseignant** restent disponibles uniquement pendant une session authentifiée et vérifiée comme enseignante. La vue élève est un aperçu enseignant du premier élève de la liste importée; les résultats de jeu émis depuis cet aperçu ne sont pas enregistrés.

Les comptes Supabase ne sont pas automatiquement les comptes de messagerie de l’école : le mot de passe scolaire ne sera reconnu que si l’établissement configure un fournisseur d’identité compatible. Ne partage jamais les mots de passe des élèves et vérifie les règles de l’établissement concernant le consentement, la durée de conservation et la suppression de leurs données.
