module Resque
  class << self
    alias_method :original_enqueue_to, :enqueue_to

    # Patch enqueue_to to return Job.create result instead of always returning true
    # This allows resque-loner's "EXISTED" return value to propagate back to the caller
    # Required for Resque 2.x compatibility where enqueue_to ignores Job.create result
    def enqueue_to(queue, klass, *args)
      # Perform before_enqueue hooks. Don't perform enqueue if any hook returns false
      before_hooks = Plugin.before_enqueue_hooks(klass).collect do |hook|
        klass.send(hook, *args)
      end
      return nil if before_hooks.any? { |result| result == false }

      # Capture and return Job.create result (allows "EXISTED" to propagate)
      result = Job.create(queue, klass, *args)

      Plugin.after_enqueue_hooks(klass).each do |hook|
        klass.send(hook, *args)
      end

      # Return actual result instead of always true
      # For resque-loner: returns "EXISTED" if duplicate, otherwise truthy value
      result.nil? ? true : result
    end
  end

  def self.enqueued?(klass, *args)
    enqueued_in?(queue_from_class(klass), klass, *args)
  end

  def self.enqueued_in?(queue, klass, *args)
    item = { class: klass.to_s, args: args }
    return nil unless Resque::Plugins::Loner::Helpers.item_is_a_unique_job?(item)
    Resque::Plugins::Loner::Helpers.loner_queued?(queue, item)
  end

  def self.remove_queue_with_loner_cleanup(queue)
    remove_queue_without_loner_cleanup(queue)
    Resque::Plugins::Loner::Helpers.cleanup_loners(queue)
  end

  class << self
    alias_method :remove_queue_without_loner_cleanup, :remove_queue
    alias_method :remove_queue, :remove_queue_with_loner_cleanup
  end
end
