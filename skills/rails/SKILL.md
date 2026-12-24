---
name: rails
description: Reference for developing Ruby on Rails applications. Use whenever writing, changing, reviewing, or debugging code in a Rails app, including models, migrations, controllers, routes, jobs, views, and tests.
---

# Rails

## Database

Avoid implementations that depend on features specific to the RDBMS in use, such as vendor-specific SQL syntax, functions, column types, or index types. Prefer what Active Record or standard SQL can express, so that the application is not tied to one database. Where no reasonable portable alternative exists, use the RDBMS-specific feature and point out the dependency.
