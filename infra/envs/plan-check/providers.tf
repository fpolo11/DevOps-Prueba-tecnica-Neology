# Raíz solo para validar y planificar sin cuenta AWS (sin bloque backend: estado local efímero).
# Reutiliza main.tf, variables, salidas y valores de dev mediante enlaces simbólicos.
# Las credenciales son ficticias y no secretas; skip_* evita llamadas a la API de AWS.
# Nunca ejecutar apply desde aquí.
provider "aws" {
  region     = var.region
  access_key = "mock-access-key"
  secret_key = "mock-secret-key"

  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true

  default_tags {
    tags = {
      Project     = var.project
      Environment = "plan-check"
      ManagedBy   = "terraform"
    }
  }
}
