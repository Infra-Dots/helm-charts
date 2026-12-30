{{/*
One in-cluster datastore: a single-replica StatefulSet with one PVC, and its Service.

Call with: root, name, values, image, uid, port, and the pre-rendered YAML blocks env, args,
probes, dataPath.

Single replica by design: these are the trial/small-install option, with no replication, no backup
and no failover. Anything you cannot lose belongs in a managed database.
*/}}
{{- define "platform.datastore" -}}
{{- $ := .root }}
{{- $name := .name }}
{{- $component := .values }}
{{- $labels := dict "root" $ "component" $name }}
{{- $fullname := printf "%s-%s" (include "platform.fullname" $) $name }}
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: {{ $fullname }}
  labels:
    {{- include "platform.labels" $ | nindent 4 }}
    {{- include "platform.selectorLabels" $labels | nindent 4 }}
spec:
  serviceName: {{ $fullname }}
  replicas: 1
  selector:
    matchLabels:
      {{- include "platform.selectorLabels" $labels | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "platform.selectorLabels" $labels | nindent 8 }}
    spec:
      automountServiceAccountToken: false
      terminationGracePeriodSeconds: 120
{{- with include "platform.imagePullSecrets" $ | trim }}
      {{- . | nindent 6 }}
{{- end }}
      securityContext:
        runAsNonRoot: true
        runAsUser: {{ $component.uid }}
        runAsGroup: {{ $component.uid }}
        fsGroup: {{ $component.uid }}
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: {{ $name }}
          image: {{ .image | quote }}
          imagePullPolicy: {{ $component.image.pullPolicy }}
          securityContext:
            allowPrivilegeEscalation: false
            # Both images write outside their data directory (a socket, a temp file), so the root
            # filesystem stays writable here.
            readOnlyRootFilesystem: false
            capabilities:
              drop: ["ALL"]
          {{- with .args }}
          args:
            {{- . | trim | nindent 12 }}
          {{- end }}
          env:
            {{- .env | trim | nindent 12 }}
          ports:
            - name: {{ $name }}
              containerPort: {{ .port }}
              protocol: TCP
          {{- with .probes }}
          {{- . | trim | nindent 10 }}
          {{- end }}
          resources:
            {{- toYaml $component.resources | nindent 12 }}
          volumeMounts:
            - name: data
              mountPath: {{ .dataPath }}
      {{- with $component.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $component.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
  volumeClaimTemplates:
    - metadata:
        name: data
      spec:
        accessModes: ["ReadWriteOnce"]
        {{- with $component.persistence.storageClass }}
        storageClassName: {{ . | quote }}
        {{- end }}
        resources:
          requests:
            storage: {{ $component.persistence.size | quote }}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ $fullname }}
  labels:
    {{- include "platform.labels" $ | nindent 4 }}
    {{- include "platform.selectorLabels" $labels | nindent 4 }}
spec:
  type: ClusterIP
  ports:
    - name: {{ $name }}
      port: {{ .port }}
      targetPort: {{ $name }}
      protocol: TCP
  selector:
    {{- include "platform.selectorLabels" $labels | nindent 4 }}
{{- end }}
