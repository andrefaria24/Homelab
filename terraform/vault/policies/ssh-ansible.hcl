# Allows signing short-lived SSH user certificates for Ansible / operator access
path "ssh-client-signer/sign/ansible" {
  capabilities = ["create", "update"]
}

path "ssh-client-signer/config/ca" {
  capabilities = ["read"]
}

path "ssh-client-signer/public_key" {
  capabilities = ["read"]
}
