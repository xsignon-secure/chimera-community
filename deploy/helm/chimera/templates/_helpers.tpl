{{- define "chimera.name" -}}{{ .Release.Name }}-chimera{{- end }}
{{- define "chimera.labels" -}}
app.kubernetes.io/name: chimera
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}
{{- define "chimera.secretName" -}}{{ .Values.secrets.existingSecret | default (include "chimera.name" .) }}{{- end }}
{{- define "chimera.redisUrl" -}}
{{- if .Values.redis.enabled -}}redis://{{ include "chimera.name" . }}-redis:6379/0{{- else -}}{{ .Values.redis.externalUrl }}{{- end -}}
{{- end }}
