require "test_helper"

class ProcessStripeEventJobTest < ActiveJob::TestCase
  setup { @org = organizations(:initech) }

  test "processes the stored event" do
    event = StripeEvent.receive(stripe_event("invoice.payment_failed", invoice_object(@org)))

    ProcessStripeEventJob.perform_now(event)

    assert_equal "past_due", @org.reload.subscription_status
  end

  test "retries on failure and keeps the error on the event" do
    event = StripeEvent.receive(stripe_event("invoice.payment_failed", invoice_object(@org)))

    with_class_method(AuditEvent, :record, ->(*, **) { raise "audit down" }) do
      assert_enqueued_with(job: ProcessStripeEventJob) { ProcessStripeEventJob.perform_now(event) }
    end

    assert_match(/audit down/, event.reload.error)
  end

  test "a deleted event is discarded" do
    event = StripeEvent.receive(stripe_event("invoice.paid", invoice_object(@org)))
    job = ProcessStripeEventJob.new(event)
    serialized = job.serialize
    event.destroy!

    assert_nothing_raised { ProcessStripeEventJob.execute(serialized) }
  end
end
