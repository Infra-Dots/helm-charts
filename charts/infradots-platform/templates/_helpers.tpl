{{- define "platform.name" -}}
{{- .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "platform.fullname" -}}
{{- if contains .Chart.Name .Release.Name }}
{{- .Release.Name | trunc 40 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 40 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "platform.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: infradots
{{- end }}

{{/* Selector labels of one component, e.g. "api". */}}
{{- define "platform.selectorLabels" -}}
app.kubernetes.io/name: {{ include "platform.name" .root }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "platform.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "platform.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/* "true"/"false": the component's own `enabled`, else whether the flavour lists it. */}}
{{- define "platform.enabled" -}}
{{- $component := index .root.Values .component }}
{{- if kindIs "bool" $component.enabled }}
{{- $component.enabled }}
{{- else }}
{{- $flavour := index .root.Values.flavours .root.Values.flavour }}
{{- if not $flavour }}
{{- fail (printf "flavour: %q is not one of %s" .root.Values.flavour (keys .root.Values.flavours | sortAlpha | join ", ")) }}
{{- end }}
{{- has .component $flavour }}
{{- end }}
{{- end }}

{{- define "platform.externalUrl" -}}
{{- if not .Values.externalUrl }}
{{- fail "externalUrl: set the URL this install is served on, e.g. https://idp.example.com" }}
{{- end }}
{{- .Values.externalUrl | trimSuffix "/" }}
{{- end }}

{{/* externalUrl's hostname, for the route and DJANGO_ALLOWED_HOSTS. */}}
{{- define "platform.host" -}}
{{- regexReplaceAll "^https?://" (include "platform.externalUrl" .) "" }}
{{- end }}

{{/* The API's in-cluster address. Its Service port is 80. */}}
{{- define "platform.internalApiUrl" -}}
{{- printf "http://%s-api" (include "platform.fullname" .) }}
{{- end }}

{{- define "platform.runnerIdpUrl" -}}
{{- default (include "platform.internalApiUrl" .) .Values.runners.idpUrl | trimSuffix "/" }}
{{- end }}

{{/* The executor's per-job websocket: wss:// for an https platform URL, ws:// for http. */}}
{{- define "platform.runnerWebsocketUrl" -}}
{{- include "platform.runnerIdpUrl" . | replace "https://" "wss://" | replace "http://" "ws://" }}/ws/worker/
{{- end }}

{{- define "platform.image" -}}
{{- $image := .image }}
{{- printf "%s:%s" $image.repository (default .defaultTag $image.tag) }}
{{- end }}

{{/* The license Secret, when the chart creates it or one was given. */}}
{{- define "platform.licenseSecretName" -}}
{{- if .Values.license.existingSecret }}
{{- .Values.license.existingSecret }}
{{- else if .Values.license.token }}
{{- printf "%s-license" (include "platform.fullname" .) }}
{{- end }}
{{- end }}

{{- define "platform.imagePullSecrets" -}}
{{- $secrets := .Values.imagePullSecrets }}
{{- with include "platform.licenseSecretName" . }}
{{- $secrets = append $secrets (dict "name" .) }}
{{- end }}
{{- with $secrets }}
imagePullSecrets:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end }}

{{/* The Secret with the platform's secret environment. Without existingSecret the chart creates it
from secretData, generating DJANGO_SECRET_KEY, IDP_JWT_KEY and IDP_ENCRYPTION_KEY when they are not
given. A database and a Redis it cannot generate: those are either in-cluster or in the Secret. */}}
{{- define "platform.secretName" -}}
{{- if .Values.platform.existingSecret }}
{{- .Values.platform.existingSecret }}
{{- else }}
{{- if and (not .Values.postgresql.enabled) (not (hasKey .Values.platform.secretData "DATABASE_URL")) }}
{{- fail "no database: set postgresql.enabled=true for one in the cluster, or give DATABASE_URL in platform.secretData or platform.existingSecret" }}
{{- end }}
{{- if and (not .Values.redis.enabled) (not (hasKey .Values.platform.secretData "REDIS_URL")) }}
{{- fail "no redis: set redis.enabled=true for one in the cluster, or give REDIS_URL in platform.secretData or platform.existingSecret" }}
{{- end }}
{{- printf "%s-credentials" (include "platform.fullname" .) }}
{{- end }}
{{- end }}

{{/* The Secret holding the in-cluster datastores' passwords and the URLs built from them. */}}
{{- define "platform.datastoreSecretName" -}}
{{- printf "%s-datastore" (include "platform.fullname" .) }}
{{- end }}

{{- define "platform.registrySecretName" -}}
{{- if .Values.registry.existingSecret }}
{{- .Values.registry.existingSecret }}
{{- else if .Values.registry.secretData }}
{{- printf "%s-registry-credentials" (include "platform.fullname" .) }}
{{- else }}
{{- fail "registry: set existingSecret (recommended) or secretData -- IDP_API_TOKEN, REGISTRY_SIGNING_KEY, REGISTRY_BLOB_URL and the bucket's credentials" }}
{{- end }}
{{- end }}

{{/* A runner's registration token: the pool's token is issued by the platform, so a fresh install
has none yet and the runner is skipped until it does (see NOTES.txt). */}}
{{- define "platform.hasToken" -}}
{{- $registration := (index .root.Values .component).registration }}
{{- if or $registration.existingSecret $registration.token }}true{{ end }}
{{- end }}

{{- define "platform.tokenSecretName" -}}
{{- $registration := (index .root.Values .component).registration }}
{{- if $registration.existingSecret }}
{{- $registration.existingSecret }}
{{- else }}
{{- printf "%s-%s" (include "platform.fullname" .root) .component }}
{{- end }}
{{- end }}

{{- define "platform.tokenSecretKey" -}}
{{- $registration := (index .root.Values .component).registration }}
{{- if $registration.existingSecret }}{{ $registration.existingSecretKey }}{{ else }}REGISTRATION_TOKEN{{ end }}
{{- end }}

{{- define "platform.proxyEnv" -}}
{{- with .Values.proxy.httpsProxy }}
- name: HTTPS_PROXY
  value: {{ . | quote }}
- name: https_proxy
  value: {{ . | quote }}
{{- end }}
{{- with .Values.proxy.httpProxy }}
- name: HTTP_PROXY
  value: {{ . | quote }}
- name: http_proxy
  value: {{ . | quote }}
{{- end }}
{{- with .Values.proxy.noProxy }}
- name: NO_PROXY
  value: {{ . | quote }}
- name: no_proxy
  value: {{ . | quote }}
{{- end }}
{{- end }}

{{- define "platform.djangoEnvFrom" -}}
- secretRef:
    name: {{ include "platform.secretName" . }}
{{- with .Values.platform.extraEnvFrom }}
{{- toYaml . }}
{{- end }}
{{- end }}

{{/* The environment shared by the API, the worker and the scheduler. */}}
{{- define "platform.djangoEnv" -}}
{{- $url := include "platform.externalUrl" . }}
- name: POD_IP
  valueFrom:
    fieldRef:
      fieldPath: status.podIP
- name: IDP_ENV
  value: prod
- name: DJANGO_SETTINGS_MODULE
  value: {{ .Values.platform.settingsModule | quote }}
- name: DJANGO_ADMIN_URL
  value: {{ .Values.platform.adminUrl | quote }}
# TLS is terminated in front of the pods, which only ever see http.
- name: DJANGO_SECURE_SSL_REDIRECT
  value: "false"
- name: DJANGO_ALLOWED_HOSTS
  value: "{{ include "platform.host" . }},{{ include "platform.fullname" . }}-api,$(POD_IP)"
- name: CORS_ALLOWED_ORIGINS
  value: {{ $url | quote }}
{{- /* An in-cluster datastore's URL is built by the chart. These are env, not envFrom, because env
wins on a duplicate name: a DATABASE_URL left over in the platform Secret does not take over. */}}
{{- if .Values.postgresql.enabled }}
- name: DATABASE_URL
  valueFrom:
    secretKeyRef:
      name: {{ include "platform.datastoreSecretName" . }}
      key: DATABASE_URL
{{- end }}
{{- if .Values.redis.enabled }}
- name: REDIS_URL
  valueFrom:
    secretKeyRef:
      name: {{ include "platform.datastoreSecretName" . }}
      key: REDIS_URL
{{- end }}
- name: IDP_URL
  value: {{ $url | quote }}
- name: IDP_APP_URL
  value: {{ $url | quote }}
- name: IDP_WEBSITE_URL
  value: {{ default $url .Values.platform.websiteUrl | quote }}
- name: IDP_COOKIE_DOMAIN
  value: {{ default (include "platform.host" .) .Values.platform.cookieDomain | quote }}
- name: IDP_ENABLED_SCHEDULES
  value: {{ join "," .Values.platform.schedules | quote }}
{{- with .Values.platform.fromEmail }}
- name: DJANGO_DEFAULT_FROM_EMAIL
  value: {{ . | quote }}
{{- end }}
{{- if not .Values.platform.email.enabled }}
- name: DJANGO_EMAIL_BACKEND
  value: django.core.mail.backends.dummy.EmailBackend
- name: IDP_EMAIL_CONFIRMATION_REQUIRED
  value: "false"
{{- end }}
{{- if eq (include "platform.enabled" (dict "root" . "component" "opa")) "true" }}
- name: OPA_URL
  value: "http://{{ include "platform.fullname" . }}-opa:8181"
{{- end }}
{{- with .Values.platform.extraEnv }}
{{- toYaml . }}
{{- end }}
{{- end }}

{{/* The paths served on externalUrl's hostname, as JSON. The dashboard takes "/" and the API every
prefix below it; the longest prefix wins in both Ingress and Gateway API, so order does not matter. */}}
{{- define "platform.routes" -}}
{{- $routes := list }}
{{- if eq (include "platform.enabled" (dict "root" . "component" "registry")) "true" }}
{{- $routes = append $routes (dict "path" "/api/registry" "exact" false "service" "registry") }}
{{- end }}
{{- $routes = append $routes (dict "path" "/api" "exact" false "service" "api") }}
{{- $routes = append $routes (dict "path" "/ws" "exact" false "service" "api") }}
{{- $routes = append $routes (dict "path" "/.well-known/terraform.json" "exact" true "service" "api") }}
{{- $routes = append $routes (dict "path" "/static" "exact" false "service" "api") }}
{{- $admin := .Values.platform.adminUrl | trimPrefix "/" | trimSuffix "/" }}
{{- if $admin }}
{{- $routes = append $routes (dict "path" (printf "/%s" $admin) "exact" false "service" "api") }}
{{- end }}
{{- if eq (include "platform.enabled" (dict "root" . "component" "app")) "true" }}
{{- $routes = append $routes (dict "path" "/" "exact" false "service" "app") }}
{{- end }}
{{- toJson $routes }}
{{- end }}
