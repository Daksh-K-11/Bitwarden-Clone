<#
.SYNOPSIS
  Deploys firebase/firestore.rules to the project in backend/service-account.json.
  Uses the Firebase Rules REST API directly (the Firebase CLI would also need
  Service Usage permissions that a Firebase Admin SDK service account lacks).
  Run the rules tests first:  cd firebase; npm run test:rules
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
& "$root\venv\Scripts\python.exe" "$root\scripts\deploy_firestore_rules.py"
