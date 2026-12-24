---
name: rails
description: Reference for developing Ruby on Rails applications. Use whenever writing, changing, reviewing, or debugging code in a Rails app, including models, migrations, controllers, routes, jobs, views, and tests.
---

# Rails

## Database

Avoid implementations that depend on features specific to the RDBMS in use, such as vendor-specific SQL syntax, functions, column types, or index types. Prefer what Active Record or standard SQL can express, so that the application is not tied to one database. Where no reasonable portable alternative exists, use the RDBMS-specific feature and point out the dependency.

## Transactions

Do not call an external API inside an Active Record transaction. While the request waits, the transaction holds a database connection and its row locks; a rollback cannot undo what the API already did; and the other side may act on data that is not committed yet. Keep a transaction short and put only database reads and writes inside it. HTTP requests, mail delivery, job enqueuing, and writes to files or the cache belong outside.

- Decide where an API call goes by whether its result is written to the database.
  - A call that only reads: make it before the transaction opens.
  - A call whose result is not needed, such as a notification or a sync: make it after the commit, in a job. Make the job enqueue only once the transaction commits by setting `enqueue_after_transaction_commit` on the job class (`true` from Rails 8.0, `:always` in 7.2).
  - A call whose result is needed, such as a payment or obtaining an external ID: split the work into three steps. Record the attempt as pending and commit, call the API with an idempotency key, then record the result and commit.
- The API call can succeed and the write that follows it can fail, so reconcile the records left pending against the API in a job.
- Do not call an API or enqueue a job in `after_save`, `after_create`, or any other callback that runs inside the transaction. Prefer an explicit call after the commit, from the object that carries out the use case, so that saving a model has no hidden side effect. Where a callback is used, make it `after_commit`. In code that cannot know whether its caller opened a transaction, use `ActiveRecord.after_all_transactions_commit` (Rails 7.2 or later).
- Let one place own the transaction: the object that carries out the use case opens it, and the methods it calls do not open their own. In a nested transaction, an `ActiveRecord::Rollback` raised in the inner block is swallowed there and the outer transaction still commits. Do not wrap a whole request in a transaction with `around_action` either, because rendering and API calls end up inside it.
- Inside the block, use methods that raise, such as `save!` and `update!`, and do not rescue an exception there and carry on.
- Give every API call a timeout, and give a call that changes something an idempotency key, so that a retry with the same key does not run it twice. Leave retries to the job.

```ruby
class PayOrder
  def initialize(order)
    @order = order
  end

  def call
    payment = order.payments.create!(status: :pending, idempotency_key: SecureRandom.uuid)

    result = PaymentGateway.charge(amount: order.total, idempotency_key: payment.idempotency_key)

    ApplicationRecord.transaction do
      payment.update!(status: :succeeded, external_id: result.id)
      order.update!(status: :paid)
    end
  end

  private

  attr_reader :order
end
```

## Strong parameters

Use strong parameters to check only the shape of the input: which keys are present, how they nest, and which attributes are allowed. They cannot check values, so put format, range, consistency, and business rules in the model or in a dedicated object that receives the parameters, and keep database constraints as the last line of defense. Answer a malformed request with 400 and an invalid value with 422.

- Read every parameter with `params.expect`, including single values such as `params.expect(:id)`. Unlike `require.permit`, it answers tampered input, such as a string where a hash belongs, with 400 instead of 500. In an app older than Rails 8.0, where `expect` does not exist, use `require.permit`.
- List the permitted attributes explicitly, per action. Do not use `permit!`, and avoid permitting an arbitrary hash such as `settings: {}`. When create and update accept different attributes, give each its own method. Write an array of hashes as `[[:name]]`, which `expect` tells apart from a single hash `[:name]`.
- Do not permit attributes that the server decides, such as `user_id`, `role`, or `status`. Set them from `current_user` or in a dedicated action. When the permitted attributes depend on the user's permissions, let the authorization layer return the list.
- Permitting a foreign key only lets it arrive; it does not verify it. Look the record up through a scope, as in `current_user.projects.find(params.expect(:project_id))`.
- Pass input that maps to no model, such as search filters, sort order, and paging, to a dedicated object that casts and checks the values. A plain Ruby object is enough; `ActiveModel::Attributes` and `ActiveModel::Validations` are an option when their casting or error messages help, not a requirement. Keep allowlists of values, such as sortable columns, there too.
- Set `config.action_controller.action_on_unpermitted_parameters` to `:raise` in development and test and to `:log` in production, so that a client sending an extra key does not break production.
- Cover the boundary in request tests: an unpermitted attribute is not assigned, and a malformed request gets 400.

```ruby
def article_params
  params.expect(article: [:title, :body, tag_ids: [], images: [[:file, :caption]]])
end
```

## Shared code

Do not add utility methods to base classes such as `ApplicationController`, `ApplicationRecord`, or `ApplicationJob`. Every subclass inherits them whether it uses them or not, and the base class turns into a pile of unrelated helpers. Instead, either move methods that belong together into an `ActiveSupport::Concern` module named for what it provides and include it only where it is used, or extract the behavior into an object of its own. This applies to parameter handling too: put shared reading or checking of parameters in such a module or object, not in `ApplicationController`.
