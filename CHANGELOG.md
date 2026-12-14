# Changelog

All notable changes to this module are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0] - 2026-11-29

First release: Docker, Google Cloud, AWS and Azure modules for a partner Cuelearn deploy, engine image v1.18.0.

### Added

- Shared contract module with a drift check.
- Azure Container Apps, AWS ECS Fargate, Docker and GCP modules, with examples, a deploy script and a guide.
- Makefile for deploy, validate and lint, and a tflint config.
- MIT license.

### Changed

- GCP: Memorystore CA, healthchecks, and tracing off without Datadog; engine image v1.18.0 ([#1](https://github.com/cuesoftinc/cuelearn-terraform-module/pull/1)).

### Fixed

- Azure: private networking for Postgres, Redis and Storage, and least-privilege identities for engine, render and jobs.
- AWS: least-privilege execution and task roles per service.
- The state bucket owner is verified and internal routes are blocked at the edge.
- Modules are formatted and the database endpoint output is marked.
