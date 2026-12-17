# Configuration (`ecosystem-core`)

Ecosystem-core is a Helm chart that installs the core components (operators) required to run
the [Cloudogu Ecosystem](https://platform.cloudogu.com/en/info/cloudogu-ecosystem/) on Kubernetes.
It works standalone or via GitOps tools such as [Argo CD](https://argoproj.github.io/cd/).

Configuration is done via the `values.yaml` file.

## Global settings

| Field                        | Type      | Description                                                                                                                |
|------------------------------|-----------|----------------------------------------------------------------------------------------------------------------------------|
| `skipPreconditionValidation` | `boolean` | Skips the [precondition check](./preparation_en.md) (e.g., in local development environments or ArgoCD). Default: `false`. |
| `loadbalancer-annotations`   | `object`  | Writes the provided key value pairs in the annotations of the loadbalancer service of the Ecosystems.                      |
| `use-lop-idp`                | `boolean` | Enables the LOP-IDP stack. Default: `false`. See [LOP-IDP stack](#lop-idp-stack-use-lop-idp).                             |

## Dogu timezone (`k8tz`)

New Helm installations enable k8tz by default. Set `k8tz.enabled: false` to opt out. Helm upgrades preserve
the current activation state, including when upgrading a release without k8tz using `--reuse-values`.
The webhook adds zoneinfo to new Pods labeled `dogu.name` in the Core release namespace. Set the IANA
timezone once for both k8tz and the Dogu Operator (default: `Europe/Berlin`):

```yaml
k8tz:
  enabled: true
global:
  timezone: America/Phoenix
```

### TLS and first installation

The Component Operator installs cert-manager. If the certificate APIs are missing when Helm renders Core,
a Job in the k8tz namespace waits for them and creates the `Issuer` and `Certificate`. Helm manages them
directly on the next upgrade. By default, cert-manager uses a self-signed issuer and its CA injector configures
the webhook. To use an existing issuer, set `k8tz.webhook.certManager.issuerRef`.

For a single Helm installation, use a Dogu Operator chart that supports `timezoneProbe` in the Core release
namespace. Its pre-install hook waits until a server-side Pod dry run returns both the configured `TZ` and
the `/usr/share/zoneinfo` mount. Core also checks injection before completing the installation. Wait for the
Dogu Operator to become available before applying the first blueprint.

Older Dogu Operator charts such as `3.39.2` ignore `timezoneProbe`. With these charts, install Core with
`components.k8s-dogu-operator.disabled: true`, wait for the Core installation to succeed, then enable the
Dogu Operator in a Helm upgrade. Do not disable a running operator to perform an upgrade.

Argo CD renders Core as a new installation on every sync. Set `k8tz.enabled: false` on existing instances
until you migrate them. Argo CD applies the Dogu Operator Component in sync wave 1 after the probe.
Leave the webhook's `/webhooks/0/clientConfig/caBundle` to the CA injector.

To enable k8tz without cert-manager managing its certificate, set
`k8tz.webhook.certManager.enabled: false` and supply `crtPEM`, `keyPEM` and `caBundle` under
`k8tz.webhook` via `--set-file`. The certificate must cover `<release>.<k8tz-namespace>.svc`.
Keep the private key out of Git and restrict access to Helm release Secrets. You manage renewal in this mode.

### Upgrading an existing instance

To activate k8tz, set `k8tz.enabled: true` and copy `data.timezone` from `k8s-dogu-operator-manager-config` to `global.timezone`.
Remove the old `timezone` key from `components.k8s-dogu-operator.valuesObject.global` or the ConfigMap referenced by
`valuesConfigRef`. Pass the complete updated values file to Helm so it does not reuse a stale override.

Normal Helm upgrades skip the probe. After enabling k8tz or changing the timezone, wait for the k8tz rollout and
verify that the operator ConfigMap shows the requested timezone. Then recreate Dogu Pods. Restarting a container
in place does not run admission. If the webhook is down, Pods can still start; recreate them after recovery.
Both the controller and the injected init container need access to `k8tz.image.repository`.

V2 Pods can contain two `TZ` entries with the same effective value. Kubernetes may warn or reject server-side
apply of the entire admitted Pod. Recreate Pods through their owning workload instead.

## Component Operator Configuration (`k8s-component-operator`)

The **Component Operator** manages the installation and lifecycle management of the components.

Note: Configuring the `image` section is rarely needed as the component-operator image is defined in the `Chart.yaml` of ecosystem-core.
You can leave the `image` section out to use the defaults.

### Example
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

| Field                     | Type      | Description                                  |
|---------------------------|-----------|----------------------------------------------|
| `image.registry`          | `string`  | Registry for the operator image              |
| `image.repository`        | `string`  | Repository name                              |
| `image.tag`               | `string`  | Tag/version                                  |
| `env.logLevel`            | `string`  | Log level (`debug`, `info`, `warn`, `error`) |
| `resourceLimits.memory`   | `string`  | Maximum allowed memory consumption           |
| `resourceRequests.cpu`    | `string`  | Minimum requested CPU resources              |
| `resourceRequests.memory` | `string`  | Minimum requested memory                     |
| `networkPolicies.enabled` | `boolean` | Enables network policies (default: `true`)   |

## Components (`components`)

Individual components of the CES can be defined under `components`.
Each entry corresponds to a component and uses a standardized schema.

### Example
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

| Field             | Type      | Description                                                                                                     |
|-------------------|-----------|-----------------------------------------------------------------------------------------------------------------|
| `disabled`        | `boolean` | Deactivates the component (default: `false`)                                                                    |
| `version`         | `string`  | Component version (e.g., Docker or Helm tag). By specifying “latest” the newest available version will be used. |
| `helmNamespace`   | `string`  | Namespace used by the component for Helm operations (default: `k8s`)                                            |
| `deployNamespace` | `string`  | Target namespace where the component is installed (default: component namespace)                                |
| `mainLogLevel`    | `string`  | Log level for the component (`debug`, `info`, `warn`, `error`)                                                  |
| `valuesObject`    | `string`  | YAML block for overwriting default values                                                                       |
| `valuesConfigRef` | `object`  | Specifies a reference to a ConfigMap and a key contained therein to override default values.                    |

## LOP-IDP stack (`use-lop-idp`)

Setting `use-lop-idp: true` activates the identity provider stack for authentication registration.
The following changes are applied automatically:

- Components `k8s-auth-registration-crd`, `lop-idp` and `postfix` are enabled.
- `k8s-dogu-operator` is configured with:
  ```yaml
  controllerManager:
    env:
      authRegistrationEnabled: true
      disablePostfixDependencyCheck: true
  ```
- `k8s-blueprint-operator` is configured with:
  ```yaml
  manager:
    env:
      authRegistrationEnabled: true
      disablePostfixDependencyCheck: true
  ```
- `k8s-service-discovery` is updated to version `6.1.0` and configured with:
  ```yaml
  exposition:
    discoverExpositionCR: true
  ```
  This translates the Exposition CRs created by the LOP-IDP sub-components into routes. Without this configuration, all paths become unreachable from outside the cluster after upgrading to `lop-idp` >= 1.2.0 (404).
- `k8s-exposition-crd` (1.0.0) is installed, providing the Exposition CRD that `k8s-service-discovery` reconciles when `discoverExpositionCR` is enabled.

When using `use-lop-idp`, the following additional values must be configured:

```yaml
defaultConfig:
  env:
    initialDomain: "your.domain.com"   # required: must be known at install time
    initialFQDN: "your.fqdn.com"       # required if enableFqdnApplier is false
```

## Backup components (`backup`)

Enables and manages the **backup stack** and its components.

```yaml
backup:
  enabled: true
  components:
    ...
```

| Field        | Type      | Description                                             |
|--------------|-----------|---------------------------------------------------------|
| `enabled`    | `boolean` | Enables the backup stack                                |
| `components` | `map`     | List of backup components, structured like `components` |

## Monitoring components (`monitoring`)

Enables and manages the **monitoring stack** and its components.
Warning: If you disable the monitoring stack you also have to disable the k8s-ces-control component!

```yaml
monitoring:
  enabled: true
  components:
    ...
```

| Field        | Type      | Description                                                 |
|--------------|-----------|-------------------------------------------------------------|
| `enabled`    | `boolean` | Enables the monitoring stack                                |
| `components` | `map`     | List of monitoring components, structured like `components` |

## Default config job (`defaultConfig`)

The default config job runs once after install and upgrade to write initial values into the CES global config and dogu configs.

```yaml
defaultConfig:
  env:
    enableFqdnApplier: false
    initialFQDN: ""
    initialDomain: ""
```

| Field                   | Type      | Description                                                                                                                            |
|-------------------------|-----------|----------------------------------------------------------------------------------------------------------------------------------------|
| `env.enableFqdnApplier` | `boolean` | Polls for the LoadBalancer IP and writes it as `fqdn` into the global config. Has no effect if `initialFQDN` is set. Default: `false`. |
| `env.initialFQDN`       | `string`  | Sets the initial `fqdn` in the global config. Takes precedence over `enableFqdnApplier`. Required when using `use-lop-idp`.            |
| `env.initialDomain`     | `string`  | Sets the initial `domain` in the global config. Required when using `use-lop-idp`.                                                     |

## Cleanup job (`cleanup`)

Before deletion (`helm uninstall`), a cleanup job is executed that deletes all components before the component operator
is deleted.

```yaml
cleanup:
  timeoutSeconds: 300
  image:
    registry: docker.io
    repository: alpine/kubectl
    tag: "1.34.0"
```

| Field              | Type      | Description                         |
|--------------------|-----------|-------------------------------------|
| `timeoutSeconds`   | `integer` | Maximum runtime in seconds          |
| `image.registry`   | `string`  | Registry for the cleanup image      |
| `image.repository` | `string`  | Repository  for the cleanup image   |
| `image.tag`        | `string`  | Tag/version   for the cleanup image |
