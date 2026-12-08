# 07 — Acesso: chaves e usuários (incl. Windows)

Guia prático de ponta a ponta: gerar ou reusar a chave, instalar no servidor,
desligar a senha com segurança e autorizar novos usuários. Cobre **Linux/macOS**
e **Windows/PowerShell** (OpenSSH nativo).

> Regra de ouro em tudo abaixo: **nunca desligue a senha nem reinicie o sshd sem
> ter, em OUTRA aba, uma sessão por chave já funcionando** — e tenha o console do
> provedor (Contabo/VNC) como rede de segurança.

---

## 1. Gerar uma chave nova

Ed25519, com passphrase, 100 rodadas de KDF:

```bash
ssh-keygen -t ed25519 -a 100 -C "seu-nome@origem-$(date +%Y)" -f ~/.ssh/id_ed25519_vps0
```

Ou use o script do repo (gera, imprime a pública e opcionalmente instala):

```bash
./scripts/nova-chave-vps.sh -n vps0                       # só gera
./scripts/nova-chave-vps.sh -n vps0 -H usuario@HOST -p 22 # gera e instala via ssh-copy-id
```

No **Windows**, o mesmo `ssh-keygen` existe no PowerShell:

```powershell
ssh-keygen -t ed25519 -a 100 -C "analista@pc-$(Get-Date -Format yyyy)" -f $env:USERPROFILE\.ssh\id_ed25519_vps0
```

## 2. Reusar uma chave que você já tem ("importar")

Não precisa gerar outra — basta a **pública** ir para o servidor.

```bash
cat ~/.ssh/id_ed25519.pub          # Linux/macOS
```
```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub   # Windows
```

- Só tem a **privada** e perdeu a `.pub`? Derive:
  `ssh-keygen -y -f ~/.ssh/SUA_CHAVE > ~/.ssh/SUA_CHAVE.pub`
- Chave **`.ppk` (PuTTY/MobaXterm)**? Abra no **PuTTYgen** e copie *"Public key for
  pasting into authorized_keys"*, ou: `puttygen chave.ppk -O public-openssh -o chave.pub`

A linha válida começa com `ssh-ed25519 AAAA...` (ou `ssh-rsa AAAA...`).

## 3. Instalar a pública no servidor

**Linux/macOS** (há acesso por senha ainda):
```bash
ssh-copy-id -i ~/.ssh/id_ed25519_vps0.pub usuario@HOST    # -p PORTA se não for 22
```

**Windows não tem `ssh-copy-id`.** Faça o equivalente por pipe (pede a senha uma vez):
```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh usuario@HOST "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
```

**Sem SSH ainda (console do provedor)** — logado no servidor, cole:
```bash
mkdir -p ~/.ssh && chmod 700 ~/.ssh
echo "ssh-ed25519 AAAA... (sua pública)" >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

Conecte (se a chave tem o nome padrão `id_ed25519`, nem precisa de `-i`):
```bash
ssh -i ~/.ssh/id_ed25519_vps0 usuario@HOST
```

## 4. "REMOTE HOST IDENTIFICATION HAS CHANGED" após reinstalar

Reinstalar o servidor gera **chaves de host novas**; a antiga no seu `known_hosts`
não bate mais e o SSH bloqueia (é o mesmo aviso de um ataque MITM — por isso
confira o fingerprint antes de aceitar). Remova a entrada velha e reconecte:

```bash
ssh-keygen -R HOST            # ex.: ssh-keygen -R 167.86.101.146  (funciona no Windows também)
ssh usuario@HOST              # aceite a nova chave (yes) após conferir o fingerprint
```

## 5. Desligar a autenticação por senha (key-only)

Pré-requisito: **a chave já entra** (teste em outra aba). Duas formas:

**a) Completa (recomendada)** — via `apply-hardening.sh`, que desliga senha +
algoritmos fortes + Fail2Ban, com backup e rollback. Antes, crie o grupo da
allowlist e inclua seu usuário (senão o `AllowGroups` te tranca fora):
```bash
sudo groupadd -f ssh-users
sudo usermod -aG ssh-users SEU_USUARIO
sudo ./scripts/apply-hardening.sh --dry-run   # tem que passar sem [x]
sudo ./scripts/apply-hardening.sh             # mantenha ESTA sessão aberta
```

**b) Mínima** — só desligar a senha, com um drop-in. O nome `00-` garante
precedência sobre o `50-cloud-init.conf` do Ubuntu (que reativa senha):
```bash
sudo tee /etc/ssh/sshd_config.d/00-no-password.conf >/dev/null <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
ChallengeResponseAuthentication no
PubkeyAuthentication yes
EOF
sudo sshd -t && sudo systemctl reload ssh
```

Confirme a config efetiva e que a senha é recusada:
```bash
sudo sshd -T | grep -iE 'passwordauthentication|kbdinteractive'   # ambos: no
```
```powershell
ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no usuario@HOST  # deve dar Permission denied (publickey)
```

Com o hardening, **root via SSH fica bloqueado** (`PermitRootLogin no`): administre
como usuário normal via `sudo`. Garanta que seu `sudo` funciona antes de fechar a
sessão de segurança.

## 6. Adicionar outro usuário

O novo usuário precisa de 3 coisas: a conta, estar no grupo `ssh-users` e ter a
**pública dele** no `authorized_keys`. Como um usuário com `sudo`:

```bash
sudo adduser NOVOUSER                 # a senha pedida serve só p/ console/sudo, NÃO loga por SSH
sudo usermod -aG ssh-users NOVOUSER   # sem isso, nem com chave ele entra (AllowGroups)

sudo mkdir -p /home/NOVOUSER/.ssh
echo "ssh-ed25519 AAAA... (pública do novo usuário)" | sudo tee /home/NOVOUSER/.ssh/authorized_keys
sudo chmod 700 /home/NOVOUSER/.ssh
sudo chmod 600 /home/NOVOUSER/.ssh/authorized_keys
sudo chown -R NOVOUSER:NOVOUSER /home/NOVOUSER/.ssh   # dono tem que ser ele (StrictModes)

sudo usermod -aG sudo NOVOUSER        # opcional: dar administração
```

Não precisa reiniciar o sshd — ele lê os grupos a cada conexão. O novo usuário
gera a chave **na máquina dele** e te envia só a `.pub`; a privada nunca sai com ele.

## Armadilhas que mais causam "Permission denied (publickey)"

| Sintoma | Causa | Correção |
|---|---|---|
| Entra por senha mas não por chave | pública não está no `authorized_keys` do usuário certo | repita a seção 3 para o usuário correto |
| Chave recusada após criar o usuário | dono do `~/.ssh` é root, não o usuário | `chown -R USER:USER ~USER/.ssh` |
| Usuário novo não entra, mesmo com chave | fora do grupo `ssh-users` | `usermod -aG ssh-users USER` |
| `sshd -T` mostra `passwordauthentication yes` | `50-cloud-init.conf` vence | use o nome `00-no-password.conf` |
| "HOST IDENTIFICATION HAS CHANGED" | host reinstalado (chave de host nova) | `ssh-keygen -R HOST` e reaceite |
