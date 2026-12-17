# Konfiguration (`ecosystem-core`)

Ecosystem-Core ist ein Helm-Chart, das die Kernkomponenten (Operatoren) installiert, die für die Ausführung des [Cloudogu-Ecosystem](https://platform.cloudogu.com/en/info/cloudogu-ecosystem/) auf Kubernetes erforderlich sind.
Es funktioniert eigenständig oder über GitOps-Tools wie [Argo CD](https://argoproj.github.io/cd/).

Die Konfiguration erfolgt über die Datei `values.yaml`.

## Globale Einstellungen

| Feld                         | Typ       | Beschreibung                                                                                                                                 |
|------------------------------|-----------|----------------------------------------------------------------------------------------------------------------------------------------------|
| `skipPreconditionValidation` | `boolean` | Überspringt die [Prüfung von Voraussetzungen](./preparation_de.md) (z. B. in lokalen Entwicklungsumgebungen oder ArgoCD). Standard: `false`. |
| `loadbalancer-annotations`   | `object`  | Schreibt die übergebenen Key-Value Pairs als Annotation in den LoadBalancer-Service des Ecosystems.                                          |
| `use-lop-idp`                | `boolean` | Aktiviert den LOP-IDP-Stack. Standard: `false`. Siehe [LOP-IDP-Stack](#lop-idp-stack-use-lop-idp).                                          |

## Dogu-Zeitzone (`k8tz`)

Bei einer Helm-Neuinstallation ist k8tz standardmäßig aktiv. Mit `k8tz.enabled: false` lässt es sich abschalten.
Bei Helm-Upgrades bleibt der bisherige Zustand erhalten. Auch mit `--reuse-values` bleibt k8tz auf Instanzen
ohne k8tz deaktiviert. Der Webhook ergänzt die Zeitzonendateien in neuen Pods mit dem Label `dogu.name` im
Namespace des Core-Releases. Die IANA-Zeitzone gilt für k8tz und den Dogu-Operator gemeinsam (Standard: `Europe/Berlin`):

```yaml
k8tz:
  enabled: true
global:
  timezone: America/Phoenix
```

### TLS und Erstinstallation

Der Component-Operator installiert cert-manager. Fehlen die Zertifikats-APIs beim Rendern des Core-Charts,
wartet ein Job im k8tz-Namespace auf die APIs und legt `Issuer` und `Certificate` an. Beim nächsten Upgrade
übernimmt Helm die Verwaltung. Standardmäßig verwendet cert-manager einen selbstsignierenden Issuer und sein
CA-Injector konfiguriert den Webhook. Für einen vorhandenen Issuer `k8tz.webhook.certManager.issuerRef` setzen.

Für die Installation in einem Helm-Aufruf ein Dogu-Operator-Chart mit `timezoneProbe` im Namespace des
Core-Releases verwenden. Dessen Pre-Install-Hook wartet, bis ein serverseitiger Pod-Dry-Run sowohl den
konfigurierten `TZ`-Wert als auch den Mount `/usr/share/zoneinfo` liefert. Core prüft die Injektion ebenfalls
vor Abschluss der Installation. Den ersten Blueprint erst anwenden, wenn der Dogu-Operator bereit ist.

Ältere Dogu-Operator-Charts wie `3.39.2` ignorieren `timezoneProbe`. In diesem Fall Core zuerst mit
`components.k8s-dogu-operator.disabled: true` installieren. Nach erfolgreicher Installation den Dogu-Operator
per Helm-Upgrade aktivieren. Einen bereits laufenden Operator für ein Upgrade aktiviert lassen.

Argo CD rendert Core bei jedem Sync als Neuinstallation. Für bestehende Instanzen bis zur Migration
`k8tz.enabled: false` setzen. Argo CD legt die Dogu-Operator-Component nach der Probe in Sync-Welle 1 an.
Das Feld `/webhooks/0/clientConfig/caBundle` des Webhooks dem CA-Injector überlassen.

Um das k8tz-Zertifikat selbst zu verwalten,
`k8tz.webhook.certManager.enabled: false` setzen und `crtPEM`, `keyPEM` und `caBundle` unter `k8tz.webhook` per
`--set-file` übergeben. Das Zertifikat muss `<Release>.<k8tz-Namespace>.svc` abdecken. Den privaten Schlüssel
nicht in Git speichern und den Zugriff auf Helm-Release-Secrets beschränken. Die Erneuerung erfolgt dann manuell.

### Upgrade einer bestehenden Instanz

Zur Aktivierung `k8tz.enabled: true` setzen und `data.timezone` aus `k8s-dogu-operator-manager-config` nach `global.timezone`
übernehmen. Den alten Schlüssel `timezone` aus `components.k8s-dogu-operator.valuesObject.global` oder der über
`valuesConfigRef` referenzierten ConfigMap entfernen. Helm die vollständige aktualisierte Values-Datei übergeben,
damit kein alter Override erhalten bleibt.

Reguläre Helm-Upgrades überspringen die Probe. Nach Aktivierung oder Zeitzonenänderung den k8tz-Rollout abwarten
und den gewünschten Wert in der ConfigMap des Operators prüfen. Dann die Dogu-Pods neu erstellen. Ein Container-Neustart
im selben Pod löst keine Admission aus. Ist der Webhook unerreichbar, können Pods weiterhin starten. Diese Pods nach
der Wiederherstellung neu erstellen. Controller und injizierter Init-Container benötigen Zugriff auf `k8tz.image.repository`.

V2-Pods können zwei `TZ`-Einträge mit demselben wirksamen Wert enthalten. Kubernetes kann warnen oder ein serverseitiges
Apply des gesamten injizierten Pods ablehnen. Pods deshalb über den zugehörigen Workload neu erstellen.

## Component-Operator-Konfiguration (`k8s-component-operator`)

Der **Component Operator** verwaltet die Installation und das Lifecycle-Management der Komponenten.

Anmerkung: Es ist selten nötig, den `image`-Bereich zu ändern, da das Component-Operator-Image durch die `Chart.yaml` von ecosystem-core festgelegt wird.
Der Bereich kann normalerweise auskommentiert bleiben.

### Beispiel
```yaml
k8s-component-operator:
  manager:
#    image:
#      registry: docker.io
#      repository: cloudogu/k8s-component-operator
#      tag: 1.12.0
    env:
      logLevel: info
    resourceLimits:
      memory: 512Mi
    resourceRequests:
      cpu: 100m
      memory: 256Mi
    networkPolicies:
      enabled: true
```

| Feld                      | Typ       | Beschreibung                                   |
|---------------------------|-----------|------------------------------------------------|
| `image.registry`          | `string`  | Registry für das Operator-Image                |
| `image.repository`        | `string`  | Repository-Name                                |
| `image.tag`               | `string`  | Tag/Version                                    |
| `env.logLevel`            | `string`  | Log-Level (`debug`, `info`, `warn`, `error`)   |
| `resourceLimits.memory`   | `string`  | Maximal erlaubter Speicherverbrauch            |
| `resourceRequests.cpu`    | `string`  | Minimal angeforderte CPU-Ressourcen            |
| `resourceRequests.memory` | `string`  | Minimal angeforderter Speicher                 |
| `networkPolicies.enabled` | `boolean` | Aktiviert Netzwerk-Policies (Standard: `true`) |

## Komponenten (`components`)

Unter `components` können einzelne Komponenten des CES definiert werden.  
Jeder Eintrag entspricht einer Komponente und nutzt ein standardisiertes Schema.

### Beispiel
```yaml
components:
  my-component:
    disabled: false
    version: "1.2.3"
    helmNamespace: "k8s"
    deployNamespace: "my-namespace"
    mainLogLevel: "info"
    valuesObject:
      replicaCount: 2
      service:
        name: "myService"
    valuesConfigRef:
      name: "configMapName"
      key: "configMapKey"    
```

| Feld              | Typ       | Beschreibung                                                                                                                  |
|-------------------|-----------|-------------------------------------------------------------------------------------------------------------------------------|
| `disabled`        | `boolean` | Deaktiviert die Komponente (Standard: `false`)                                                                                |
| `version`         | `string`  | Version der Komponente (z. B. Docker- oder Helm-Tag). Durch Angabe von "latest" wird die neuste verfügbare Version verwendet. |
| `helmNamespace`   | `string`  | Namespace, den die Komponente für Helm-Operationen nutzt (Standard: `k8s`)                                                    |
| `deployNamespace` | `string`  | Ziel-Namespace, in den die Komponente installiert wird (Standard: Namespace der Komponente)                                   |
| `mainLogLevel`    | `string`  | Log-Level für die Komponente (`debug`, `info`, `warn`, `error`)                                                               |
| `valuesObject`    | `object`  | YAML-Block zum Überschreiben von Standardwerten                                                                               |
| `valuesConfigRef` | `object`  | Angabe einer Referenz auf eine ConfigMap und einen darin enthaltenen Key zum Überschreiben von Standardwerten.                |

## LOP-IDP-Stack (`use-lop-idp`)

Mit `use-lop-idp: true` wird der Identity-Provider-Stack für die Authentifizierungsregistrierung aktiviert.
Folgende Änderungen werden automatisch vorgenommen:

- Die Komponenten `k8s-auth-registration-crd`, `lop-idp` und `postfix` werden aktiviert.
- `k8s-dogu-operator` wird konfiguriert mit:
  ```yaml
  controllerManager:
    env:
      authRegistrationEnabled: true
      disablePostfixDependencyCheck: true
  ```
- `k8s-blueprint-operator` wird konfiguriert mit:
  ```yaml
  manager:
    env:
      authRegistrationEnabled: true
      disablePostfixDependencyCheck: true
  ```
- `k8s-service-discovery` wird auf Version `6.1.0` aktualisiert und konfiguriert mit:
  ```yaml
  exposition:
    discoverExpositionCR: true
  ```
  Dadurch werden die von den LOP-IDP-Sub-Komponenten erzeugten Exposition-CRs in Routen übersetzt. Ohne diese Konfiguration sind nach einem Upgrade auf `lop-idp` >= 1.2.0 alle Pfade von außen nicht erreichbar (404).
- `k8s-exposition-crd` (1.0.0) wird installiert; es stellt die Exposition-CRD bereit, die `k8s-service-discovery` bei aktiviertem `discoverExpositionCR` verarbeitet.

Bei Verwendung von `use-lop-idp` müssen zusätzlich folgende Werte konfiguriert werden:

```yaml
defaultConfig:
  env:
    initialDomain: "your.domain.com"   # erforderlich: muss zur Installationszeit bekannt sein
    initialFQDN: "your.fqdn.com"       # erforderlich, wenn enableFqdnApplier false ist
```

## Backup-Komponenten (`backup`)

Aktiviert und verwaltet den **Backup-Stack** und dessen Komponenten.

```yaml
backup:
  enabled: true
  components:
    ...
```

| Feld         | Typ       | Beschreibung                                                |
|--------------|-----------|-------------------------------------------------------------|
| `enabled`    | `boolean` | Aktiviert den Backup-Stack                                  |
| `components` | `map`     | Liste der Backup-Komponenten, strukturiert wie `components` |

## Monitoring-Komponenten (`monitoring`)

Aktiviert und verwaltet den **Monitoring-Stack** und dessen Komponenten.
Achtung: Wenn der Monitoring-Stack deaktiviert wird, muss auch die k8s-ces-control-Komponente deaktiviert werden!

```yaml
monitoring:
  enabled: true
  components:
    ...
```

| Feld         | Typ       | Beschreibung                                                    |
|--------------|-----------|-----------------------------------------------------------------|
| `enabled`    | `boolean` | Aktiviert den Monitoring-Stack                                  |
| `components` | `map`     | Liste der Monitoring-Komponenten, strukturiert wie `components` |

## Default-Config-Job (`defaultConfig`)

Der Default-Config-Job läuft einmalig nach Installation und Upgrade und schreibt initiale Werte in die globale CES-Konfiguration und die Dogu-Konfigurationen.

```yaml
defaultConfig:
  env:
    enableFqdnApplier: false
    initialFQDN: ""
    initialDomain: ""
```

| Feld                    | Typ       | Beschreibung                                                                                                                                                      |
|-------------------------|-----------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `env.enableFqdnApplier` | `boolean` | Wartet auf die LoadBalancer-IP und schreibt sie als `fqdn` in die globale Konfiguration. Hat keine Auswirkung, wenn `initialFQDN` gesetzt ist. Standard: `false`. |
| `env.initialFQDN`       | `string`  | Setzt die initiale `fqdn` in der globalen Konfiguration. Hat Vorrang vor `enableFqdnApplier`. Erforderlich bei Verwendung von `use-lop-idp`.                      |
| `env.initialDomain`     | `string`  | Setzt die initiale `domain` in der globalen Konfiguration. Erforderlich bei Verwendung von `use-lop-idp`.                                                         |

## Cleanup-Job (`cleanup`)

Vor dem Löschen (`helm uninstall`) wird ein Cleanup-Job ausgeführt, der alle Komponenten löscht bevor der Component-Operator gelöscht wird. 

```yaml
cleanup:
  timeoutSeconds: 300
  image:
    registry: docker.io
    repository: alpine/kubectl
    tag: "1.34.0"
```

| Feld               | Typ       | Beschreibung                        |
|--------------------|-----------|-------------------------------------|
| `timeoutSeconds`   | `integer` | Maximale Laufzeit in Sekunden       |
| `image.registry`   | `string`  | Registry für das Cleanup-Image      |
| `image.repository` | `string`  | Repository  für das Cleanup-Image   |
| `image.tag`        | `string`  | Tag/Version   für das Cleanup-Image |
