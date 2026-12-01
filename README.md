# VPN WireGuard sur Azure : Terraform, Ansible, monitoring et CI/CD

Un serveur VPN WireGuard déployé sur Azure en Infrastructure as Code, supervisé
avec Prometheus et Grafana, et mis à jour automatiquement par GitHub Actions.

## Architecture

~~~
 PC / telephone ──(tunnel WireGuard, UDP 51820)──► VM Ubuntu (Azure)
                                                    ├─ WireGuard + NAT
                                                    ├─ node_exporter + metriques WireGuard
                                                    ├─ Prometheus (127.0.0.1)
                                                    └─ Grafana (10.8.0.1:3000, via le VPN seulement)

 Azure Monitor ──► alertes email (VM down, CPU, credits CPU)

 GitHub ──(OIDC, sans mot de passe)──► Azure
   Pull request : fmt / validate / plan + syntax-check Ansible
   Merge sur main : terraform apply + ansible-playbook
~~~

## Technologies

| Outil | Role |
|---|---|
| Terraform | VM, reseau, NSG, IP statique, alertes Azure Monitor. State dans Azure Storage |
| Ansible | Installation et configuration de WireGuard, Prometheus, Grafana (idempotent) |
| WireGuard | VPN |
| Prometheus + Grafana | Metriques de la VM et des peers WireGuard |
| Azure Monitor | Alertes par email |
| GitHub Actions | CI/CD avec authentification OIDC |

## Prerequis

- Un compte Azure et un compte GitHub
- Azure Cloud Shell (Bash), qui contient deja `az`, `terraform`, `ansible` et `git`
- Le client WireGuard sur ton poste

## Deploiement pas a pas

Dans Azure Cloud Shell :

~~~bash
git clone https://github.com/<toi>/vpn-azure-wireguard.git && cd vpn-azure-wireguard
./scripts/bootstrap.sh backend              # cle SSH + stockage du state
cp terraform.tfvars.example terraform.tfvars  # puis mets ton email
terraform init && terraform apply           # cree l'infrastructure

cd ansible
./gen_inventory.sh ..
ansible-galaxy collection install -r requirements.yml
export ANSIBLE_CONFIG=$PWD/ansible.cfg
ansible-playbook site.yml                   # WireGuard
ansible-playbook monitoring.yml             # Prometheus + Grafana
cat clients/client1.conf                    # config a importer dans WireGuard
cd ..
~~~

Activer ensuite le CI/CD :

~~~bash
gh auth login
gh repo create vpn-azure-wireguard --private --source=. --remote=origin
./scripts/bootstrap.sh ci <ton-user>/vpn-azure-wireguard <ton-email>
git add . && git commit -m "init" && git push -u origin main
~~~

## Ajouter un client VPN

Ajoute une ligne dans `ansible/group_vars/vpn.yml` :

~~~yaml
  - { name: client3, ip: "{{ wg_network }}.4" }
~~~

Ouvre une pull request : la CI verifie le plan. Au merge, le deploiement
ajoute le peer sur le serveur. Recupere le `.conf` avec
`ansible-playbook site.yml` depuis Cloud Shell.

## Monitoring

- Grafana : `http://10.8.0.1:3000` (VPN actif), utilisateur `admin`
- Dashboard conseille : Node Exporter Full (ID 1860)
- Requete WireGuard : `wireguard_peer_connected`
- Alertes Azure Monitor : VM down, CPU > 80 %, credits CPU bas

## Securite

- `ssh_allowed_cidr` vaut `*` par defaut : a restreindre a ton IP en production
- Grafana et Prometheus ne sont pas exposes sur Internet
- Aucun secret dans Git : state, cles WireGuard et mots de passe sont ignores
- Identite CI en OIDC, role Contributor limite a deux groupes de ressources
- Les fichiers `clients/*.conf` contiennent des cles privees : ne pas les partager en clair

## Cout et nettoyage

Quelques euros par mois (VM B2ats + IP statique). Pour economiser :
`az vm deallocate -g rg-vpn-tf -n vm-vpn-tf`.

Pour tout supprimer :

~~~bash
terraform destroy
az group delete -n rg-tfstate
~~~

## Captures d'ecran

Voir le dossier `docs/` (Grafana, alertes, pull request avec checks verts).
