#!/usr/bin/env bash
# Genera el dashboard por pestañas (pestañas de Grafana 13) a partir de los 3 dashboards.
# Cada pestaña conserva sus propias variables (section-level variables, Grafana >= 13.1).
set -euo pipefail

DIR="$(cd "$(dirname "$0")/../provisioning/dashboards/Hotel Nacional Fiware" && pwd)"
OUT="$DIR/dashboard-por-pestañas.json"

jq -n \
  --slurpfile cob "$DIR/dashboard-de-cobertura.json" \
  --slurpfile con "$DIR/dashboard-de-consumo.json" \
  --slurpfile hdo "$DIR/dashboard-de-consumo-por-hdo.json" '
  # Prefija los nombres de elementos y desplaza los ids para evitar colisiones
  def section($d; $prefix; $offset; $title):
    ($d.spec.elements | with_entries(
        .key = "\($prefix)-\(.key)"
        | .value.spec.id += $offset
        # Los paneles con datasource "-- Dashboard --" apuntan al panel fuente por id
        | (.value.spec.data.spec.queries[]?.spec.query
            | select(.group == "datasource") | .spec.panelId) |= (if . != null then . + $offset else . end)
    )) as $elements
    | {
        elements: $elements,
        tab: {
          kind: "TabsLayoutTab",
          spec: {
            title: $title,
            variables: $d.spec.variables,
            layout: ($d.spec.layout
              | .spec.items |= map(.spec.element.name = "\($prefix)-\(.spec.element.name)"))
          }
        }
      };

  [ section($cob[0]; "cobertura"; 100; "Cobertura"),
    section($con[0]; "consumo";   200; "Consumo"),
    section($hdo[0]; "hdo";       300; "Consumo por HDO") ] as $s
  | $cob[0] as $base
  | {
      apiVersion: $base.apiVersion,
      kind: "Dashboard",
      metadata: { name: "gemellux-dashboard-por-pestanas" },
      spec: {
        annotations: $base.spec.annotations,
        cursorSync: "Off",
        editable: true,
        elements: ($s | map(.elements) | add),
        layout: { kind: "TabsLayout", spec: { tabs: ($s | map(.tab)) } },
        links: [],
        liveNow: false,
        preload: false,
        tags: [],
        timeSettings: $base.spec.timeSettings,
        title: "Dashboard por Pestañas",
        variables: []
      }
    }' > "$OUT"

echo "Generado: $OUT"
