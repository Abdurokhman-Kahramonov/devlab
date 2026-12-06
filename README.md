# devlab

> Working name. Early development: nothing to install yet.

**devlab** is a free, open-source DevOps practice lab that runs entirely on your own computer.
You install [Multipass](https://canonical.com/multipass) and devlab, open the web UI, pick a lesson
and get real Ubuntu VMs with a terminal in your browser. Solve the task, click **Check**, and see
what passed. Break things freely: every lab resets in one click.

Topics: Linux and bash, systemd, networking, nginx, PostgreSQL, Docker, Kubernetes, CI/CD,
AWS/GCP, observability, and security.

## Status
Pre-release. See [project.md](project.md) for the full design and the milestone plan in
[docs/plans/roadmap.md](docs/plans/roadmap.md).

## Building from source
Requirements: JDK 25.

```bash
./mvnw verify                                    # build + tests + format check
java -jar devlab-app/target/devlab-app-*.jar     # open http://127.0.0.1:7777
./mvnw spotless:apply                            # fix formatting
```

## License
Code: [MIT](LICENSE). Lab content (`labs/`): [CC BY 4.0](LICENSE-CONTENT).
