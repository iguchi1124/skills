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
  - A call whose result is not needed, such as a notification or a sync: make it after the commit, in a job.
  - A call whose result is needed, such as a payment or obtaining an external ID: split the work into three steps. Record the attempt as pending and commit, call the API with an idempotency key, then record the result and commit.
- The API call can succeed and the write that follows it can fail, so reconcile the records left pending against the API in a job.
- Do not call an API or enqueue a job in `after_save`, `after_create`, or any other callback that runs inside the transaction. Prefer an explicit call after the commit, from the object that carries out the use case, so that saving a model has no hidden side effect. Where a callback is used, make it `after_commit`.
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

## Row locks

Lock a row only when the lock is worth its cost. A row lock makes every transaction that writes to or locks the same row wait in line, each waiting transaction keeps holding a database connection and a thread, and locking more than one row brings the risk of a deadlock. Whether plain reads wait as well depends on the RDBMS. Weigh that cost against what a conflict would do without the lock: how much harm a wrong result does, whether it can be put right afterwards, and how often two writes really collide. Reach for a lock last, after these alternatives:

- When one `UPDATE` statement can express the change, use an atomic or conditional update and no lock: `update_counters`, or `where(status: :pending).update_all(...)` followed by a check of the number of rows updated. `update_all` skips validations and callbacks; when the change needs them, use a row lock and `update!` instead.
- To keep a duplicate from existing, use a unique constraint. A lock cannot protect a row that does not exist yet.
- For edits by people that collide across requests, use optimistic locking with `lock_version`. A row lock cannot span requests.

Consider a row lock only when the code must read the current values, decide on them, and then write with more than one statement or to more than one row. That shape alone does not make the lock worth it. It is worth it when a conflict would leave a result that is wrong and hard to put right, such as checking a balance, withdrawing from it, and recording the withdrawal. It is not worth it when writes rarely collide and a stale result is corrected by saving again, such as a save from an administration screen that a few people use; take no lock there. A project's decision not to lock in such a place applies this rule and does not conflict with it.

When a lock is used:

- Take it with `with_lock` and decide on the values read after the lock is held. `with_lock` opens a transaction, locks the row, and reloads it; a decision made on values read before the lock defeats the lock.
- Lock one record found by its primary key. Lock the parent that owns the data, such as the order, not each child row, and do not lock the result of a range query.
- Do not lock a row that many requests update, such as a shared total. Update it atomically instead.
- When more than one record must be locked, fix the order, for example parent before child and ascending ID among records of one kind.
- Keep the locked section short. As in any transaction, no external API call or job enqueuing belongs inside it.
- Do not retry in place on `ActiveRecord::Deadlocked` or `ActiveRecord::LockWaitTimeout`. Let the whole transaction roll back, and leave the retry to the job or answer the request with 409 or 503.
- Call `lock` and `with_lock` without arguments. Clauses such as `SKIP LOCKED`, `NOWAIT`, and `FOR SHARE`, and advisory locks, are specific to the RDBMS, so the rule under Database applies to them.
- Do not rely on the isolation level to prevent a conflict. Its default differs between RDBMSs, so prevent the conflict explicitly with a conditional update, a constraint, or a lock.

One statement can express the change, so a conditional update is used and no lock:

```ruby
updated = Order.where(id: order.id, status: :pending).update_all(status: :paid, updated_at: Time.current)
raise AlreadyPaid if updated.zero?
```

The code reads, decides, and writes twice, and a wrong balance cannot be put right afterwards, so a row lock is used:

```ruby
account.with_lock do
  raise InsufficientBalance if account.balance < amount

  account.update!(balance: account.balance - amount)
  account.withdrawals.create!(amount: amount)
end
```

## Callbacks

Use an Active Record callback only for work that puts the record's own data in order. A callback runs implicitly on every save, so it may hold only what should happen no matter who saves the record and by which path, the console, seeds, test factories, data migrations, and administration screens included. Work that belongs to one operation goes in the object that carries out that operation, as an explicit call.

These suit a callback. Where a declarative feature does the same job, prefer it to a hand-written callback.

- Normalizing the record's own attributes: `normalizes` (Rails 7.1 or later), otherwise `before_validation`.
- Deriving a value from the record's own attributes, such as a subtotal: `before_save`.
- Default values: a database default or `attribute :name, default:`, not `after_initialize`.
- Keeping associations in step: options such as `dependent:`, `counter_cache:`, and `touch:`.
- Synchronizing derived data kept elsewhere, such as a search index or a cache: an `after_commit` callback that only enqueues a job.

These do not:

- Side effects outside the database, such as mail, external API calls, broadcasts, and job enqueuing other than the case above.
- Creating or updating records of other models, such as a notification.
- Business flow and state transitions, such as what follows the publishing of an article.
- Work that needs an `if:` condition to tell one context from another, or a flag attribute to skip it. Needing either shows that the work does not belong on every save.

When a callback is written:

- Do not rely on it to guarantee an invariant. `update_all`, `update_columns`, `insert_all`, `delete_all`, `update_counters`, and similar methods skip callbacks, and so does the conditional update that Row locks recommends. Put a condition that must always hold in a database constraint.
- For the same reason, write a record that must not have gaps, such as an audit log, as an explicit call and not as a callback.
- Express a condition that stops a save as a validation. `throw :abort` in a `before_` callback leaves no error message, so the caller cannot tell why the save failed.
- Do not save the record inside its own callbacks. Set attributes in `before_save`, and do not call `update` in `after_save`.
- Register the callback by method name and make the method private. Do not pass a long block or lambda.
- Do not use `after_initialize` or `after_find`. They run for every record loaded and slow down every list.
- Put a callback that several models share in an `ActiveSupport::Concern` module, as Shared code says.

A value derived from the record's own attributes is set in a callback:

```ruby
class OrderItem < ApplicationRecord
  before_save :set_subtotal

  private

  def set_subtotal
    self.subtotal = unit_price * quantity
  end
end
```

Work that belongs to one operation is an explicit call in the object that carries it out:

```ruby
class PublishArticle
  def initialize(article)
    @article = article
  end

  def call
    article.update!(status: :published, published_at: Time.current)
    ArticleMailer.published(article).deliver_later
  end

  private

  attr_reader :article
end
```

## HTTP API

Design an HTTP API around resources, as a RESTful API. Express reading, listing, creating, updating, and deleting with a URL that names the resource and the HTTP method that means that operation; in Rails, that is `resources` and the standard controller actions. Follow RFC 9110 for what a method, status code, header, or media type means, including which methods are safe and which are idempotent, and RFC 9205 for building an API on HTTP. Do not give an existing part of HTTP a meaning of your own.

### Custom actions

When a business operation does not fit the standard operations naturally, a custom action with `POST` or `QUERY` is allowed. Choose the method by what the operation does, not by its name.

- `POST`: an operation that cannot be treated as a safe query, such as one that changes state. Examples are cancelling an order and confirming a verification.
- `QUERY`: a safe and idempotent query or computation that takes its conditions or input in the request body, such as previewing an order without changing anything. Its meaning follows RFC 10008.

An action on one resource has the URL `/{resources}/{id}/{action}`, which is a member route:

```ruby
resources :orders do
  member do
    post :cancel   # POST /orders/:id/cancel
    query :preview # QUERY /orders/:id/preview
  end
end
```

The `query` route helper exists from Rails 8.2, and an older app rejects the QUERY method. Where the app cannot route QUERY, point that out instead of silently choosing another method.

- Name the action with a short verb whose business intent is clear, such as `cancel`, `verify`, or `preview`.
- Do not redefine ordinary CRUD as actions named `get`, `create`, `update`, or `delete`.
- Do not use `GET` or `QUERY` for an operation in which the client asks for a change of state. A `verify` that stores the verified state or consumes a token is a `POST`.
- Make sure a `QUERY` action really is safe and idempotent. Incidental work such as access logging does not count against safety, and idempotent does not mean that the response stays the same as time passes or the data changes.
- Define for each action the states in which it can run, the state it leaves, its side effects, its input, its output, and its errors, in the API specification.
- Define what happens when the action is run again. Do not assume from `POST` that it is idempotent or safe to retry.
- When the operation's own history or progress has to be managed, consider modelling it as a resource of its own instead.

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
