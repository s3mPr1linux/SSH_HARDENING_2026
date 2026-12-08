#!/usr/bin/env bash
# =====================================================================
#  nova-chave-vps.sh — gera um par de chaves SSH Ed25519 para um destino
#  (ex.: uma VPS) e opcionalmente instala a pública no servidor.
#
#  Uso:
#    ./scripts/nova-chave-vps.sh [-n NOME] [-c COMENTARIO] [-H user@host]
#                                [-p PORTA] [--sem-senha] [--forca]
#
#  Exemplos:
#    ./scripts/nova-chave-vps.sh -n vps0
#        -> cria ~/.ssh/id_ed25519_vps0 (+ .pub), pedindo passphrase, e
#           imprime a pública pronta para colar em authorized_keys.
#    ./scripts/nova-chave-vps.sh -n vps0 -H analista@191.x.x.x -p 2222
#        -> cria a chave e já envia a pública via ssh-copy-id.
#
#  Padrões: Ed25519, 100 rodadas de KDF (-a 100), passphrase OBRIGATÓRIA
#  (use --sem-senha só para automação, ciente do risco). Nunca sobrescreve
#  uma chave existente sem --forca.
# =====================================================================
set -euo pipefail

NAME="vps0"
COMMENT=""
HOSTSPEC=""
PORT=""
NO_PASS=0
FORCE=0

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
info()  { printf '\033[36m[*]\033[0m %s\n' "$*"; }
die()   { red "[x] $*"; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--nome)       NAME="${2:?informe o nome}"; shift ;;
    -c|--comentario) COMMENT="${2:?informe o comentario}"; shift ;;
    -H|--host)       HOSTSPEC="${2:?informe user@host}"; shift ;;
    -p|--porta)      PORT="${2:?informe a porta}"; shift ;;
    --sem-senha)     NO_PASS=1 ;;
    --forca|--force) FORCE=1 ;;
    -h|--help)       sed -n '2,25p' "$0"; exit 0 ;;
    *) die "opção desconhecida: $1 (use --help)" ;;
  esac
  shift
done

command -v ssh-keygen >/dev/null || die "ssh-keygen não encontrado (instale o openssh-client)."

# saneia o nome para compor o arquivo (só letras, números, _ . -)
safe="$(printf '%s' "$NAME" | tr -c 'A-Za-z0-9_.-' '_')"
[[ -n "$safe" ]] || die "nome inválido."
KEY="$HOME/.ssh/id_ed25519_${safe}"
[[ -n "$COMMENT" ]] || COMMENT="${USER:-user}@${safe}-$(date +%Y)"

mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"

if [[ -e "$KEY" || -e "${KEY}.pub" ]]; then
  if (( FORCE )); then
    info "sobrescrevendo chave existente ($KEY) — --forca"
    rm -f "$KEY" "${KEY}.pub"
  else
    die "já existe $KEY — reutilize a pública (${KEY}.pub) ou passe --forca para recriar."
  fi
fi

info "gerando chave Ed25519 em $KEY (comentário: $COMMENT)"
if (( NO_PASS )); then
  red "    AVISO: chave SEM passphrase (equivale a senha em texto puro no disco)."
  ssh-keygen -t ed25519 -a 100 -C "$COMMENT" -f "$KEY" -N ""
else
  echo "    Defina uma passphrase forte quando for pedido (protege a chave se o disco vazar)."
  ssh-keygen -t ed25519 -a 100 -C "$COMMENT" -f "$KEY"
fi
chmod 600 "$KEY"; chmod 644 "${KEY}.pub"

green "[ok] chave criada:"
echo "     privada: $KEY"
echo "     pública: ${KEY}.pub"
echo
info "chave pública (cole em ~/.ssh/authorized_keys do servidor):"
echo "------------------------------------------------------------------"
cat "${KEY}.pub"
echo "------------------------------------------------------------------"

if [[ -n "$HOSTSPEC" ]]; then
  echo
  info "instalando a pública em $HOSTSPEC via ssh-copy-id..."
  cp_args=(-i "${KEY}.pub")
  [[ -n "$PORT" ]] && cp_args+=(-p "$PORT")
  if ssh-copy-id "${cp_args[@]}" "$HOSTSPEC"; then
    green "[ok] pública instalada. Teste o acesso:"
    echo "     ssh -i $KEY ${PORT:+-p $PORT }$HOSTSPEC"
  else
    red "[x] ssh-copy-id falhou. Instale manualmente colando a pública acima em ~/.ssh/authorized_keys."
  fi
else
  echo
  info "para instalar no servidor depois:"
  echo "     ssh-copy-id -i ${KEY}.pub ${PORT:+-p PORTA }usuario@HOST"
  echo "   ou, pelo console do provedor (sem SSH ainda), no servidor:"
  echo "     mkdir -p ~/.ssh && chmod 700 ~/.ssh"
  echo "     echo '$(cat "${KEY}.pub")' >> ~/.ssh/authorized_keys"
  echo "     chmod 600 ~/.ssh/authorized_keys"
fi

echo
info "dica: no seu ~/.ssh/config, fixe a chave para esse host:"
cat <<EOF
     Host ${safe}
         HostName   SEU_IP_OU_DNS
         User       SEU_USUARIO
         Port       ${PORT:-22}
         IdentityFile ${KEY}
         IdentitiesOnly yes
EOF
