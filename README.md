# Mutuelle · Cotisations (application Android native)

Application Android 100 % hors ligne, écrite en Flutter (Dart), pour gérer les cotisations d'une mutuelle ou d'une association. Aucun HTML : c'est une vraie application native.

## Fonctions
- **Accueil** : solde, enregistrer une cotisation (recherche rapide du membre), prester un membre, nouvelle cotisation, cotisations en cours, caisse (dépenses et amendes), relances WhatsApp/SMS, sauvegarde et restauration, alertes d'échéance.
- **Membres** : recherche, ajout, profil avec statut et prestations, export PDF et Excel.
- **Rapport** : bilan individuel et bilan de l'association (graphique, détail par cotisation), export PDF et Excel.
- **Paramètres** : plusieurs associations avec logo, code PIN, rôles (président, trésorier, membre), historique des modifications.
- Cotisations périodiques (hebdomadaire, mensuelle, trimestrielle, annuelle) ou exceptionnelles, reçu PDF par versement.

## Obtenir l'APK
1. Dans le dépôt GitHub, ouvrir l'onglet **Actions**.
2. Choisir **Construire l'APK Android**, puis **Run workflow**.
3. À la fin (environ 5 à 10 minutes), ouvrir l'exécution et télécharger l'archive **Mutuelle-apk** : elle contient `app-release.apk`.
4. Copier l'APK sur le téléphone et l'installer (autoriser les sources inconnues si Android le demande).

## Données
Elles sont stockées dans un fichier sur le téléphone. Faire une sauvegarde régulière (Paramètres > Sauvegarder). Le fichier de sauvegarde est compatible avec celui de la version HTML.

## Limites
- Le code PIN et les rôles protègent contre les erreurs et les regards, pas contre une personne qui sait lire les fichiers de l'appareil.
- Les alertes d'échéance s'affichent à l'ouverture de l'application (pas de notification en arrière-plan).
- L'export « Excel » est un fichier .xls simple, ouvert sans problème par Excel et Google Sheets.
