provider "helm" {
  kubernetes = {
    config_path = var.kubeconfig_path
  }
}

provider "kubernetes" {
  config_path = var.kubeconfig_path
}

resource "helm_release" "agones" {
  name             = "agones"
  repository       = "https://agones.dev/chart/stable"
  chart            = "agones"
  version          = "1.62.0"
  namespace        = "agones-system"
  create_namespace = true
  wait             = true
  timeout          = 600
}

resource "helm_release" "cert_manager" {
  name       = "cert-manager"
  repository = "oci://quay.io/jetstack/charts"
  chart      = "cert-manager"
  version    = "v1.22.0"

  namespace        = "cert-manager"
  create_namespace = true
  timeout          = 600

  set = [
    {
      name  = "crds.enabled"
      value = "true"
    }
  ]
}

# This executes the script that updated the CA and shit
resource "null_resource" "configure_agones_tls" {
  triggers = {
    always_run = timestamp()
  }

  provisioner "local-exec" {
    interpreter = ["bash"]
    command     = "${path.module}/../scripts/configure-agones-tls.sh"
  }

  depends_on = [
    helm_release.agones,
    helm_release.cert_manager,
  ]
}
