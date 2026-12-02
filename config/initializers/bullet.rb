# N+1 queries: logged and shown in a page footer in development, raised in test.
if defined?(Bullet)
  Rails.application.configure do
    config.after_initialize do
      Bullet.enable = true
      if Rails.env.development?
        Bullet.bullet_logger = true
        Bullet.rails_logger = true
        Bullet.add_footer = true
      elsif Rails.env.test?
        Bullet.raise = true
      end
    end
  end
end
