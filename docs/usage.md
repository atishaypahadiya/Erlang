# Usage

## In CI

Add Erlang to a workflow as one step after checkout. The step exits with Erlang's exit code, so failing findings fail the job, and it uploads the report as an artifact.

```yaml
steps:
  - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
  - uses: atishaypahadiya/Erlang@dc1d6565919aad0a350af98cdac0d6c3a22ea2a7
    with:
      path: ./my-service
```

`path` is the service directory. `node-version` sets the Node.js version, 22 by default, and `name` names the artifact.
