import gleam/int
import gleam/io
import gleam/list
import testcontainer
import testcontainer_compose
import testcontainer_compose/error

pub fn main() {
  io.println("━━━ testcontainer_compose dev runner ━━━")

  let cfg =
    testcontainer_compose.from_file("dev/docker-compose.sample.yml")
    |> testcontainer_compose.with_project_name("dev_test")
    |> testcontainer_compose.with_env_override("POSTGRES_PASSWORD", "devsecret")

  case testcontainer_compose.formula(cfg) {
    Error(err) -> print_error(err)
    Ok(f) -> {
      io.println("ok: formula built — spinning up stack…")
      case
        testcontainer.with_standalone_formula(f, fn(stack) {
          let svcs = testcontainer_compose.services(stack)
          io.println("services up: " <> int.to_string(list.length(svcs)))
          list.each(svcs, fn(svc) {
            io.println(
              "  "
              <> testcontainer_compose.service_name(svc)
              <> " ("
              <> testcontainer_compose.service_image(svc)
              <> ")",
            )
          })
          Ok(Nil)
        })
      {
        Ok(_) -> io.println("done: stack torn down")
        Error(err) -> print_error(err)
      }
    }
  }
}

fn print_error(err: error.Error) -> Nil {
  let msg = case err {
    error.ComposeFileNotFound(path) -> "compose file not found: " <> path
    error.InvalidYaml(path, reason) ->
      "invalid yaml at " <> path <> ": " <> reason
    error.ComposeFailed(path, reason) ->
      "compose failed for " <> path <> ": " <> reason
  }
  io.println("error: " <> msg)
}
