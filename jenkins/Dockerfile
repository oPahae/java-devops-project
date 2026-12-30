FROM maven:3.9.11-eclipse-temurin-21 AS tools
FROM docker:28-cli AS cli
FROM jenkins/jenkins:lts-jdk21
USER root
RUN apt-get update && apt-get install -y --no-install-recommends openssh-client git ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=tools /usr/share/maven /usr/share/maven
COPY --from=cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=cli /usr/local/libexec/docker/cli-plugins/ /usr/local/libexec/docker/cli-plugins/
ENV PATH="/usr/share/maven/bin:${PATH}"
USER jenkins
RUN jenkins-plugin-cli --plugins workflow-aggregator git github credentials-binding junit pipeline-stage-view
