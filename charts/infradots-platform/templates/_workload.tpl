{{/*
One component's Deployment, and its Service when the component listens on a port.

Call with: root, name, values (the component's own values), image, uid, and optionally port,
servicePort, readOnly, fsGroup, gracePeriod, and these pre-rendered YAML blocks: command, args,
env, envFrom, probes, volumeMounts, volumes, initContainers, podAnnotations.
*/}}
{{- define "platform.workload" -}}
{{- $ := .root }}
{{- $name := .name }}
{{- $component := .values }}
{{- $labels := dict "root" $ "component" $name }}
{{- $port := .port }}
{{- $servicePort := default 80 .servicePort }}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "platform.fullname" $ }}-{{ $name }}
  labels:
    {{- include "platform.labels" $ | nindent 4 }}
    {{- include "platform.selectorLabels" $labels | nindent 4 }}
spec:
  revisionHistoryLimit: 3
  replicas: {{ $component.replicaCount }}
  selector:
    matchLabels:
      {{- include "platform.selectorLabels" $labels | nindent 6 }}
  template:
    metadata:
      {{- if or $component.podAnnotations .podAnnotations }}
      annotations:
        {{- with .podAnnotations }}
        {{- . | trim | nindent 8 }}
        {{- end }}
        {{- with $component.podAnnotations }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- end }}
      labels:
        {{- include "platform.selectorLabels" $labels | nindent 8 }}
        {{- with $component.podLabels }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
    spec:
      serviceAccountName: {{ include "platform.serviceAccountName" $ }}
      automountServiceAccountToken: {{ $.Values.serviceAccount.automountServiceAccountToken }}
      terminationGracePeriodSeconds: {{ default 60 .gracePeriod }}
{{- with include "platform.imagePullSecrets" $ | trim }}
      {{- . | nindent 6 }}
{{- end }}
      {{- with $component.priorityClassName }}
      priorityClassName: {{ . }}
      {{- end }}
      securityContext:
        runAsNonRoot: true
        runAsUser: {{ .uid }}
        runAsGroup: {{ .uid }}
        {{- if .fsGroup }}
        fsGroup: {{ .uid }}
        {{- end }}
        seccompProfile:
          type: RuntimeDefault
      {{- with .initContainers }}
      initContainers:
        {{- . | trim | nindent 8 }}
      {{- end }}
      containers:
        - name: {{ $name }}
          image: {{ .image | quote }}
          imagePullPolicy: {{ .pullPolicy }}
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: {{ .readOnly | default false }}
            capabilities:
              drop: ["ALL"]
          {{- with .command }}
          command:
            {{- . | trim | nindent 12 }}
          {{- end }}
          {{- with .args }}
          args:
            {{- . | trim | nindent 12 }}
          {{- end }}
          env:
            {{- .env | trim | nindent 12 }}
            {{- with $component.extraEnv }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
          {{- with .envFrom }}
          envFrom:
            {{- . | trim | nindent 12 }}
          {{- end }}
          {{- with $port }}
          ports:
            - name: http
              containerPort: {{ . }}
              protocol: TCP
          {{- end }}
          {{- with .probes }}
          {{- . | trim | nindent 10 }}
          {{- end }}
          resources:
            {{- toYaml $component.resources | nindent 12 }}
          {{- with .volumeMounts }}
          volumeMounts:
            {{- . | trim | nindent 12 }}
          {{- end }}
      {{- with .volumes }}
      volumes:
        {{- . | trim | nindent 8 }}
      {{- end }}
      {{- with $component.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $component.affinity }}
      affinity:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $component.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
{{- if $port }}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ include "platform.fullname" $ }}-{{ $name }}
  labels:
    {{- include "platform.labels" $ | nindent 4 }}
    {{- include "platform.selectorLabels" $labels | nindent 4 }}
spec:
  type: ClusterIP
  ports:
    - name: http
      port: {{ $servicePort }}
      targetPort: http
      protocol: TCP
  selector:
    {{- include "platform.selectorLabels" $labels | nindent 4 }}
{{- end }}
{{- end }}
