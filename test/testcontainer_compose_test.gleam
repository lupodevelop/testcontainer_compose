import gleam/list
import gleam/string
import gleeunit
import testcontainer
import testcontainer/formula
import testcontainer_compose
import testcontainer_compose/error

@external(erlang, "test_helpers_ffi", "getenv")
fn getenv(name: String) -> Result(String, Nil)

pub fn main() -> Nil {
  gleeunit.main()
}

fn integration_enabled() -> Bool {
  case getenv("TESTCONTAINERS_INTEGRATION") {
    Ok("true") -> True
    Ok("1") -> True
    _ -> False
  }
}

// ---------------------------------------------------------------------------
// Builder API tests (no docker required)
// ---------------------------------------------------------------------------

pub fn from_file_returns_config_test() {
  let _cfg = testcontainer_compose.from_file("./compose.yml")
  Nil
}

pub fn with_project_name_test() {
  let _cfg =
    testcontainer_compose.from_file("./compose.yml")
    |> testcontainer_compose.with_project_name("my_test")
  Nil
}

pub fn with_env_override_test() {
  let _cfg =
    testcontainer_compose.from_file("./compose.yml")
    |> testcontainer_compose.with_env_override("PG_PASS", "secret123")
    |> testcontainer_compose.with_env_override("REDIS_PASS", "topsecret")
  Nil
}

// ---------------------------------------------------------------------------
// Validation tests (no docker required)
// ---------------------------------------------------------------------------

pub fn formula_fails_on_missing_file_test() {
  let cfg = testcontainer_compose.from_file("/nonexistent/compose.yml")
  case testcontainer_compose.formula(cfg) {
    Error(error.ComposeFileNotFound(_)) -> Nil
    _ -> panic as "expected ComposeFileNotFound"
  }
}

pub fn formula_returns_standalone_formula_test() {
  let _ref: fn(
    formula.StandaloneFormula(
      testcontainer_compose.ComposeServices,
      error.Error,
    ),
    fn(testcontainer_compose.ComposeServices) -> Result(Nil, error.Error),
  ) -> Result(Nil, error.Error) = testcontainer.with_standalone_formula
  Nil
}

pub fn with_compose_fails_on_missing_file_test() {
  let cfg = testcontainer_compose.from_file("/nonexistent/compose.yml")
  let result = testcontainer_compose.with_compose(cfg, fn(_) { Ok(Nil) })
  case result {
    Error(error.ComposeFileNotFound(_)) -> Nil
    _ -> panic as "expected ComposeFileNotFound"
  }
}

pub fn formula_fails_on_relative_missing_file_test() {
  let cfg = testcontainer_compose.from_file("./does-not-exist.yml")
  case testcontainer_compose.formula(cfg) {
    Error(error.ComposeFileNotFound(_)) -> Nil
    _ -> panic as "expected ComposeFileNotFound"
  }
}

// ---------------------------------------------------------------------------
// Parser tests on real JSON (no docker required)
// ---------------------------------------------------------------------------

const sample_compose_json = "{
  \"name\": \"sample\",
  \"services\": {
    \"redis\": {
      \"image\": \"redis:7-alpine\",
      \"ports\": [
        {\"target\": 6379, \"published\": \"16379\", \"protocol\": \"tcp\", \"mode\": \"ingress\"}
      ]
    },
    \"postgres\": {
      \"image\": \"postgres:16-alpine\",
      \"ports\": [
        {\"target\": 5432, \"published\": 15432, \"protocol\": \"tcp\", \"mode\": \"ingress\"}
      ]
    }
  }
}"

pub fn parse_services_json_two_services_test() {
  case
    testcontainer_compose.parse_services_json("./fake.yml", sample_compose_json)
  {
    Ok(services) -> {
      case list.length(services) {
        2 -> Nil
        _ -> panic as "expected 2 services"
      }
    }
    Error(_) -> panic as "parse should succeed"
  }
}

pub fn parse_services_json_extracts_image_test() {
  let assert Ok(services) =
    testcontainer_compose.parse_services_json("./fake.yml", sample_compose_json)
  let names_and_images =
    list.map(services, fn(s) {
      #(
        testcontainer_compose.service_name(s),
        testcontainer_compose.service_image(s),
      )
    })
  let sorted =
    list.sort(names_and_images, fn(a, b) { string.compare(a.0, b.0) })
  case sorted {
    [#("postgres", "postgres:16-alpine"), #("redis", "redis:7-alpine")] -> Nil
    _ -> panic as "service names/images mismatch"
  }
}

pub fn parse_services_json_published_string_test() {
  let assert Ok(services) =
    testcontainer_compose.parse_services_json("./fake.yml", sample_compose_json)
  let assert Ok(redis) =
    list.find(services, fn(s) {
      testcontainer_compose.service_name(s) == "redis"
    })
  case testcontainer_compose.service_ports(redis) {
    [#(16_379, 6379)] -> Nil
    _ -> panic as "redis ports should map 16379:6379"
  }
}

pub fn parse_services_json_published_int_test() {
  let assert Ok(services) =
    testcontainer_compose.parse_services_json("./fake.yml", sample_compose_json)
  let assert Ok(pg) =
    list.find(services, fn(s) {
      testcontainer_compose.service_name(s) == "postgres"
    })
  case testcontainer_compose.service_ports(pg) {
    [#(15_432, 5432)] -> Nil
    _ -> panic as "postgres ports should map 15432:5432"
  }
}

pub fn parse_services_json_empty_services_test() {
  let json_str = "{\"name\": \"empty\", \"services\": {}}"
  case testcontainer_compose.parse_services_json("./fake.yml", json_str) {
    Error(error.InvalidYaml(_, _)) -> Nil
    _ -> panic as "empty services should fail"
  }
}

pub fn parse_services_json_malformed_test() {
  case
    testcontainer_compose.parse_services_json("./fake.yml", "{not valid json")
  {
    Error(error.InvalidYaml(_, _)) -> Nil
    _ -> panic as "malformed json should fail"
  }
}

// ---------------------------------------------------------------------------
// Integration tests (require Docker daemon, gated by TESTCONTAINERS_INTEGRATION)
// ---------------------------------------------------------------------------

pub fn integration_with_compose_lifecycle_test() {
  case integration_enabled() {
    False -> Nil
    True -> {
      let cfg =
        testcontainer_compose.from_file(
          "./test/fixtures/integration-compose.yml",
        )
        |> testcontainer_compose.with_project_name("tc_compose_itest")

      let result =
        testcontainer_compose.with_compose(cfg, fn(stack) {
          let svcs = testcontainer_compose.services(stack)
          case list.length(svcs) {
            2 -> Ok(Nil)
            n -> {
              let _ = n
              panic as "expected 2 services in fixture"
            }
          }
        })

      case result {
        Ok(_) -> Nil
        Error(_) -> panic as "with_compose lifecycle failed"
      }
    }
  }
}

pub fn integration_formula_lifecycle_test() {
  case integration_enabled() {
    False -> Nil
    True -> {
      let cfg =
        testcontainer_compose.from_file(
          "./test/fixtures/integration-compose.yml",
        )
        |> testcontainer_compose.with_project_name("tc_compose_formula_itest")

      let assert Ok(f) = testcontainer_compose.formula(cfg)

      let result =
        testcontainer.with_standalone_formula(f, fn(stack) {
          let svcs = testcontainer_compose.services(stack)
          case list.length(svcs) {
            2 -> Ok(Nil)
            _ -> panic as "expected 2 services in fixture"
          }
        })

      case result {
        Ok(_) -> Nil
        Error(_) -> panic as "formula lifecycle failed"
      }
    }
  }
}
