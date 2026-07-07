# GitLab CI

## Skeleton (Docker method)

```yaml
stages: [test, build, deploy]

variables:
  IMAGE: $CI_REGISTRY_IMAGE

test:                          # only if the user chose a test stage
  stage: test
  image: maven:3.9-eclipse-temurin-17   # or node:20 for React
  script:
    - mvn -B test              # or: npm ci && npm test
  rules:
    - if: $CI_COMMIT_BRANCH == "main"

build:
  stage: build
  image: docker:27
  services: [docker:27-dind]
  script:
    - docker login -u $CI_REGISTRY_USER -p $CI_REGISTRY_PASSWORD $CI_REGISTRY
    - docker build
        --build-arg VITE_API_URL=$API_URL     # React only
        -t $IMAGE:$CI_COMMIT_SHA -t $IMAGE:latest .
    - docker push $IMAGE:$CI_COMMIT_SHA
    - docker push $IMAGE:latest
  rules:
    - if: $CI_COMMIT_BRANCH == "main"

deploy:
  stage: deploy
  image: alpine:3.20
  resource_group: production          # prevents overlapping deploys
  environment: { name: production, url: https://$DOMAIN }
  before_script:
    - apk add --no-cache openssh-client
    - mkdir -p ~/.ssh
    - echo "$SSH_PRIVATE_KEY" > ~/.ssh/id_ed25519 && chmod 600 ~/.ssh/id_ed25519
    - echo "$SSH_KNOWN_HOSTS" >> ~/.ssh/known_hosts
  script:
    - ssh -p $SSH_PORT $SSH_USER@$VM_HOST "mkdir -p $DEPLOY_PATH"   # create if missing, never clobbers
    - scp -P $SSH_PORT docker-compose.yml deploy/deploy.sh $SSH_USER@$VM_HOST:$DEPLOY_PATH/
    - ssh -p $SSH_PORT $SSH_USER@$VM_HOST
        "cd $DEPLOY_PATH && IMAGE_TAG=$CI_COMMIT_SHA bash deploy.sh"
  rules:
    - if: $CI_COMMIT_BRANCH == "main"
      when: manual              # manual mode; use `on_success` for auto
      # manual gates keep the pipeline "blocked" — add `allow_failure: false`
```

## Key points

- **Manual vs auto** is just `when: manual` vs `when: on_success` on the deploy job's rule. Per-environment: duplicate the deploy job (`deploy:staging`, `deploy:prod`) with different branch rules, variables, and `environment:` names.
- **Registry**: CI pushes with the built-in `$CI_REGISTRY_USER`/`$CI_REGISTRY_PASSWORD` — nothing to configure. The VM pulls with a **deploy token** (Settings → Repository → Deploy tokens, scope `read_registry`).
- **CI/CD variables** (Settings → CI/CD → Variables): mark `SSH_PRIVATE_KEY` and `SSH_KNOWN_HOSTS` as *masked* where possible and **protected** so they only exist on protected branches. Non-sensitive: `VM_HOST`, `SSH_USER`, `SSH_PORT`, `DEPLOY_PATH`, `API_URL` — scope per environment when there are several.
- **`resource_group`** serialises deploys to the same environment — always set it.
- **known_hosts**: `ssh-keyscan -p <port> <vm-ip>` once, store as variable.
- **SSH-method (non-docker)**: build stage produces the artifact (`mvn package` → `artifacts: paths: [target/*.jar]`), deploy stage rsyncs it — see `references/deploy-ssh.md`.
- **Self-hosted runner on the VM**: deploy job runs locally, drop all ssh/scp — see `references/deploy-runner.md`; tag the job (`tags: [vm-prod]`).
