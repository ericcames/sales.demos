# ===========================================================================
# ui_proxy.tf — reach the IdM web UI from a browser, with no tunnel (#998).
# ===========================================================================
# IdM's UI only works on IdM's own name. Its Apache redirects any other Host
# to https://<fqdn>/, and its JSON-RPC API refuses a Referer that is not
# https://<fqdn>/ipa. That name only resolves on the secondary network, so a
# plain passthrough Route reaches nothing but a redirect.
#
# THE FIX is the reverse proxy Red Hat documents for the IdM UI: a small Apache
# that rewrites Host, Referer, redirects and the session cookie's domain,
# behind an edge Route. The browser sees the router's certificate, like every
# other demo URL here.
#
# THE BACKEND LEG IS VERIFIED, NOT TRUSTED. hostAliases maps the IdM FQDN to
# the idm-https Service, so the proxy connects to IdM by its real name and SNI
# and the peer-name check both match IdM's certificate. The CA comes from the
# server itself: configure_idm_server.yml copies /etc/ipa/ca.crt into the
# idm-ca ConfigMap and restarts the proxy. Until then the proxy answers 503
# instead of proxying unverified. A wrong CA gives 500 — measured on #998.
#
# CREATED ONLY WHEN THE APPS DOMAIN IS KNOWN, because the Route host and the
# rewrites need it. Everything here is in this root's state, so the one
# removal path, teardown_idm.yml, removes it with the server.
# ===========================================================================

locals {
  # IdM's UI only: the AD server's state (vm_role=ad) must not create it.
  ui_proxy = var.openshift_apps_domain != "" && var.vm_role == "idm"
  idm_fqdn = "${local.idm_vm_name}.${var.idm_domain}"
  # The one name this root can produce: os linux, role idm, count 1 and no
  # suffix are pinned in variables.tf, and provision_idm.yml asserts it.
  idm_vm_name  = "idm-lnx-1"
  ui_host      = "idm-${var.namespace}.${var.openshift_apps_domain}"
  ui_labels    = { "app.kubernetes.io/part-of" = "sales-demos", "app.kubernetes.io/managed-by" = "terraform", "sales-demos/role" = "idm" }
  proxy_labels = merge(local.ui_labels, { "app" = "idm-ui-proxy" })

  # Apache evaluates <IfFile> at startup, which is why the CA publish step
  # restarts the pod rather than waiting for the ConfigMap volume to refresh.
  proxy_conf = <<-EOT
    ServerName https://${local.ui_host}:443
    # Redirects Apache builds itself stay on https, although the router
    # reaches this pod over plain http.
    UseCanonicalName On

    <IfFile /etc/idm-ca/ca.crt>
      SSLProxyEngine on
      SSLProxyVerify require
      SSLProxyCheckPeerName on
      SSLProxyCACertificateFile /etc/idm-ca/ca.crt

      RedirectMatch ^/$ /ipa/ui/
      <Location /ipa>
        ProxyPass https://${local.idm_fqdn}/ipa
        ProxyPassReverse https://${local.idm_fqdn}/ipa
        ProxyPassReverse http://${local.idm_fqdn}/ipa
        ProxyPassReverseCookieDomain ${local.idm_fqdn} ${local.ui_host}
        RequestHeader edit Referer ^https://${replace(local.ui_host, ".", "\\.")}/ https://${local.idm_fqdn}/
      </Location>
    </IfFile>

    <IfFile !/etc/idm-ca/ca.crt>
      ErrorDocument 503 "IdM's CA has not been published to this proxy yet. Run IdM Day 1 - 2 Configure."
      RewriteEngine on
      RewriteRule ^ - [R=503,L]
    </IfFile>
  EOT
}

resource "kubernetes_service" "idm_https" {
  count = local.ui_proxy ? 1 : 0

  metadata {
    name      = "idm-https"
    namespace = var.namespace
    labels    = local.ui_labels
  }

  spec {
    type = "ClusterIP"
    selector = {
      "sales-demos/vm" = local.idm_vm_name
    }
    port {
      name        = "https"
      port        = 443
      target_port = 443
    }
  }

  depends_on = [module.vm]
}

# Filled by configure_idm_server.yml from /etc/ipa/ca.crt on the server, so
# Terraform creates it empty and never touches its data again. Owning it here
# means destroy removes it, and a rebuilt server never meets a stale CA.
resource "kubernetes_config_map" "idm_ca" {
  count = local.ui_proxy ? 1 : 0

  metadata {
    name      = "idm-ca"
    namespace = var.namespace
    labels    = local.ui_labels
  }

  data = {}

  lifecycle {
    ignore_changes = [data]
  }
}

resource "kubernetes_config_map" "idm_ui_proxy" {
  count = local.ui_proxy ? 1 : 0

  metadata {
    name      = "idm-ui-proxy"
    namespace = var.namespace
    labels    = local.ui_labels
  }

  data = {
    "idm-proxy.conf" = local.proxy_conf
  }
}

resource "kubernetes_deployment" "idm_ui_proxy" {
  count = local.ui_proxy ? 1 : 0

  metadata {
    name      = "idm-ui-proxy"
    namespace = var.namespace
    labels    = local.proxy_labels
  }

  spec {
    replicas = 1

    selector {
      match_labels = { "app" = "idm-ui-proxy" }
    }

    template {
      metadata {
        labels = local.proxy_labels
        annotations = {
          # A config change rolls the pod; Apache reads its config once.
          "sales-demos/proxy-conf-sha" = sha256(local.proxy_conf)
        }
      }

      spec {
        host_aliases {
          ip        = kubernetes_service.idm_https[0].spec[0].cluster_ip
          hostnames = [local.idm_fqdn]
        }

        container {
          name  = "httpd"
          image = var.idm_ui_proxy_image

          port {
            container_port = 8080
          }

          readiness_probe {
            tcp_socket {
              port = 8080
            }
            period_seconds = 10
          }

          resources {
            requests = { cpu = "10m", memory = "32Mi" }
            limits   = { memory = "128Mi" }
          }

          volume_mount {
            name       = "conf"
            mount_path = "/etc/httpd/conf.d/idm-proxy.conf"
            sub_path   = "idm-proxy.conf"
          }
          volume_mount {
            name       = "ca"
            mount_path = "/etc/idm-ca"
            read_only  = true
          }
        }

        volume {
          name = "conf"
          config_map {
            name = kubernetes_config_map.idm_ui_proxy[0].metadata[0].name
          }
        }
        volume {
          name = "ca"
          config_map {
            name = kubernetes_config_map.idm_ca[0].metadata[0].name
          }
        }
      }
    }
  }
}

resource "kubernetes_service" "idm_ui_proxy" {
  count = local.ui_proxy ? 1 : 0

  metadata {
    name      = "idm-ui-proxy"
    namespace = var.namespace
    labels    = local.ui_labels
  }

  spec {
    type     = "ClusterIP"
    selector = { "app" = "idm-ui-proxy" }
    port {
      name        = "http"
      port        = 8080
      target_port = 8080
    }
  }
}

resource "kubernetes_manifest" "idm_ui_route" {
  count = local.ui_proxy ? 1 : 0

  # The router adds annotations and labels of its own; see the same block on
  # the demo Routes in ../ocpvirt/main.tf.
  computed_fields = [
    "metadata.annotations",
    "metadata.labels",
  ]

  manifest = {
    apiVersion = "route.openshift.io/v1"
    kind       = "Route"
    metadata = {
      name      = "idm"
      namespace = var.namespace
      labels    = local.ui_labels
    }
    spec = {
      host = local.ui_host
      to = {
        kind   = "Service"
        name   = "idm-ui-proxy"
        weight = 100
      }
      port = {
        targetPort = "http"
      }
      tls = {
        termination                   = "edge"
        insecureEdgeTerminationPolicy = "Redirect"
      }
      wildcardPolicy = "None"
    }
  }

  depends_on = [kubernetes_service.idm_ui_proxy]
}
