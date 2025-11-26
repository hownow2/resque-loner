# CLAUDE.md - AI Assistant Guide for resque-loner

## Project Overview

**resque-loner** is a Ruby gem plugin for [Resque](https://github.com/resque/resque) that adds unique job functionality. It ensures that only one job with the same payload can exist in a queue at any time, preventing duplicate job processing.

**Version:** 1.3.2
**License:** MIT
**Ruby Dependency:** >= 2.3 (tested up to 3.2)
**Resque Dependency:** >= 1.27

## Quick Reference Commands

```bash
# Install dependencies
bundle install

# Run primary tests (RSpec - resque-loner specific)
bundle exec rake spec

# Run legacy Resque test suite
bundle exec rake test

# Run linting
bundle exec rubocop

# Default rake task (runs spec)
bundle exec rake
```

## Codebase Structure

```
resque-loner/
├── lib/
│   ├── resque-loner.rb              # Main entry point, loads all modules
│   ├── resque-loner/
│   │   ├── unique_job.rb            # Core UniqueJob module (include this in jobs)
│   │   ├── helpers.rb               # Loner helper methods for queue tracking
│   │   ├── legacy_helpers.rb        # JSON encode/decode utilities
│   │   └── version.rb               # VERSION constant
│   └── resque-ext/
│       ├── job.rb                   # Monkey patches Resque::Job (create, reserve, destroy)
│       └── resque.rb                # Extends Resque module (enqueue_to, enqueued?, etc.)
├── spec/
│   ├── spec_helper.rb               # RSpec configuration
│   ├── loner_spec.rb                # Main test suite for unique job functionality
│   └── support/
│       └── redis_instance.rb        # Test Redis server management
├── test/                            # Legacy Resque test suite (from resque 1.22.0)
├── tasks/
│   ├── redis.rake                   # Redis management rake tasks
│   └── resque.rake                  # Resque rake tasks
└── .github/workflows/
    ├── ci.yml                       # Main CI: matrix tests across Ruby/Resque/Redis versions
    └── rubocop.yml                  # Separate RuboCop workflow
```

## Architecture

### How Unique Jobs Work

1. When a job is enqueued, resque-loner creates a Redis key to mark it as queued
2. Key format: `loners:queue:{queue_name}:job:{md5_hash_of_payload}`
3. If the key exists, the job is rejected (returns `"EXISTED"`)
4. When job is reserved (dequeued) or destroyed, the key is deleted

### Key Classes/Modules

| Module | Purpose |
|--------|---------|
| `Resque::Plugins::UniqueJob` | Include in job classes to make them unique |
| `Resque::Plugins::Loner::Helpers` | Static methods for queue key management |
| `Resque::Plugins::Loner::LegacyHelpers` | JSON encoding, class constantization |

### Method Overrides (lib/resque-ext/)

The plugin monkey-patches these Resque::Job methods:
- `create` → `create_with_loner`: Checks/sets loner key before creating job
- `reserve` → `reserve_with_loner`: Clears loner key when job is dequeued
- `destroy` → `destroy_with_loner`: Clears loner keys for destroyed jobs

## Creating a Unique Job

```ruby
class MyUniqueJob
  include Resque::Plugins::UniqueJob
  @queue = :my_queue

  # Optional: TTL for the uniqueness lock (seconds, default: -1 = forever)
  @loner_ttl = 300

  # Optional: Keep lock after execution (seconds, default: 0 = immediate unlock)
  @loner_lock_after_execution_period = 60

  def self.perform(arg1, arg2)
    # Job implementation
  end
end
```

## API Methods Added to Resque

```ruby
# Check if a unique job is currently queued
Resque.enqueued?(MyUniqueJob, arg1, arg2)  # => true/false/nil

# Check if queued in a specific queue
Resque.enqueued_in?(:my_queue, MyUniqueJob, arg1, arg2)

# Enqueue returns "EXISTED" if duplicate
result = Resque.enqueue(MyUniqueJob, arg1)  # => "OK" or "EXISTED"
```

## Testing

### Running Tests Locally

Tests require Redis. The test suite can either:
1. Use an existing Redis on localhost:6379 (set `RESQUE_LONER_DISABLE_TEST_REDIS_SERVER=1`)
2. Start its own Redis instance automatically

```bash
# With external Redis
RESQUE_LONER_DISABLE_TEST_REDIS_SERVER=1 bundle exec rake spec

# Let tests manage Redis
bundle exec rake spec
```

### CI Matrix

The CI tests against combinations of:
- **Ruby:** 2.3, 2.4, 2.5, 2.6, 2.7, 3.0, 3.1, 3.2
- **Resque:** master, ~> 2.4.0, ~> 1.27
- **Redis gem:** ~> 4.x, ~> 5.x

## Code Style

- Uses RuboCop with `rubocop-rake` and `rubocop-rspec` extensions
- Configuration in `.rubocop.yml` inherits from `.rubocop_todo.yml`
- `Style/FrozenStringLiteralComment` is disabled
- Run `bundle exec rubocop` before committing

## Important Conventions

1. **JSON Serialization**: Job arguments go through JSON encode/decode cycle, so symbol/string keys in hashes are equivalent
2. **Hash Argument Order**: Hash arguments are sorted before hashing, so `{a: 1, b: 2}` equals `{b: 2, a: 1}`
3. **Inline Mode**: Uniqueness checking is bypassed when `Resque.inline?` is true
4. **Thread Safety**: Uses Redis MULTI for atomic enqueue operations

## Common Issues

### Redis 5.0 Compatibility
Recent fix (commit 3fcfa4d) addresses Redis pipelining deprecation warning for Redis 5.0 compatibility.

### Resque 2.x Compatibility
Commit d1c4413 fixes `enqueue_to` to return `Job.create` result, allowing the `"EXISTED"` return value to propagate correctly.

## File Naming Note

The main library file is `lib/resque-loner.rb` (with hyphen), which is standard for gem naming but flagged by RuboCop's `Naming/FileName` cop (excluded in config).
