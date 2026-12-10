# Dashboards de Monitoreo - Hotel Nacional de Cuba

![Grafana](https://img.shields.io/badge/Grafana-F46800?style=for-the-badge&logo=grafana&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-316192?style=for-the-badge&logo=postgresql&logoColor=white)
![Cuba](https://img.shields.io/badge/Hotel-Nacional%20de%20Cuba-red?style=for-the-badge)

Sistema de visualización de consumos energéticos para el [Hotel Nacional de Cuba](https://elhotelnacionaldecuba.com/).
Monitorea en tiempo real el consumo de electricidad, agua, gas y diesel, con alertas de cobertura.

> [!note]  
> _Este proyecto no posee información sensible ni expone el funcionamiento interno de la institución, solo posee la
> visualización y diseños sugeridos con consultas a una database mockeada_

## Dashboards

### 1. Dashboard de Cobertura

- Estado de combustibles (Diesel, Gas, Agua)
- Indicadores visuales por colores
- Medidor de porcentaje y valores reales

![](./docs/screenshots/coverage.png)

### 2. Dashboard de Consumo

- Monitoreo por tipo de energía
- Períodos: Diario, Mensual, Anual
- Comparativa: Real vs Planificado vs Año Anterior

![](./docs/screenshots/consumption.png)

### 3. Consumo por HDO

- Consumo eléctrico por habitación ocupada
- Análisis de eficiencia energética

![](./docs/screenshots/consumption_hdo.png)

### 4. Dashboard por Pestañas

- Une los tres dashboards anteriores en pestañas (Cobertura, Consumo, Consumo por HDO)
- Cada pestaña tiene sus propias variables (variables a nivel de sección, requiere Grafana ≥ 13.1)
- Se genera con `./scripts/build-tabs-dashboard.sh`

![](./docs/screenshots/tabs.png)

## Tecnologías

- **Grafana** - Visualización
- **PostgreSQL** - Base de datos, la estructura se encuentra en [este documento](./docs/Estructura_tabla_PostgreSQL.md)
- **JSON** - Configuración dashboards

## Instalación y Uso

Este repositorio está configurado para desplegarse automáticamente mediante
[**Grafana Provisioning**](https://grafana.com/tutorials/provision-dashboards-and-data-sources).

### Docker Compose

Puedes levantar el entorno montando la carpeta `provisioning/` directamente en el contenedor de Grafana:

```yaml
services:
  postgres:
    image: postgres:latest
    environment:
      POSTGRES_USER: gemellux
      POSTGRES_PASSWORD: gemellux
      POSTGRES_DB: gemelluxdb
    ports:
      - "5432:5432"
    volumes:
      - postgres_data:/var/lib/postgresql/data

  grafana:
    image: grafana/grafana:latest
    ports:
      - "3000:3000"
    environment:
      GF_SECURITY_ADMIN_USER: admin
      GF_SECURITY_ADMIN_PASSWORD: admin
      GF_POSTGRES_USER: gemellux
      GF_POSTGRES_PASSWORD: gemellux
    volumes:
      # Monta la carpeta de provisioning/ y grafana.ini local en el contenedor
      - ./provisioning:/etc/grafana/provisioning
      - ./grafana.ini:/etc/grafana/grafana.ini:ro

volumes:
  postgres_data:
```

### Configuración del Datasource

El archivo `provisioning/datasources/default.yml` ya incluye la configuración para el datasource de PostgreSQL
(`grafana-postgresql-datasource`).

El usuario y la contraseña de la base de datos no están en el archivo: Grafana los lee de variables de entorno del
contenedor
([interpolación en provisioning](https://grafana.com/docs/grafana/latest/administration/provisioning/#using-environment-variables)).
Defínelas en el servicio de Grafana:

| Variable               | Descripción                                   |
|-|-|
| `GF_POSTGRES_USER`     | Usuario de PostgreSQL que usará el datasource |
| `GF_POSTGRES_PASSWORD` | Contraseña de ese usuario                     |

> [!note]  
> Grafana interpreta cualquier `$` como inicio de una variable. Si la contraseña contiene `$`, pásala por la variable de
> entorno (`$GF_POSTGRES_PASSWORD`, no `${GF_POSTGRES_PASSWORD}`) o escríbela como `$$`.

> [!important]  
> Asegúrate de que tu instancia de PostgreSQL tenga cargada la base de datos con la tabla `consumption_data` para que
> las consultas SQL de los dashboards funcionen correctamente.

---

_Sistema desarrollado para la gestión eficiente de recursos del Hotel Nacional de Cuba_
