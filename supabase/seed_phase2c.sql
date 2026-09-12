-- Phase 2C: Instagram Masterclass product.
-- As of 2026-06 this is a SINGLE-video product. It used to bundle two workshops
-- (Workshop 1 "The Instagram Masterclass" = vimeo 1170793578, and Workshop 2
-- "Build Your Instagram" = vimeo 1172362926). The 1170793578 clip was removed;
-- the product now serves only 1172362926 ("instagram live") via the single-video
-- path (resource_type = 'video', product.vimeo_id/vimeo_hash). Idempotent.

insert into public.products (
  slug, title, short_description, long_description,
  price_cents, vimeo_id, vimeo_hash, resource_type,
  thumbnail_url, stripe_payment_link, stripe_payment_link_id, status
) values (
  'instagram-masterclass',
  'The Instagram Masterclass',
  'Everything we know about building an Instagram following that converts to real-world client work.',
  'Two workshops bundled into one purchase. Workshop 1, the Instagram Masterclass, is the content + algorithm playbook for building reach on Instagram. Workshop 2, Build Your Instagram, is the companion 30-day makeover covering profile setup, on-camera confidence, and turning DMs into clients. Both unlock immediately after purchase.',
  9100,
  '1172362926',
  '00c9d85f60',
  'video',
  '/og-images/instagram-masterclass.jpg',
  'https://buy.stripe.com/dRmeVcfBQdzgbWh1qn5Rm1s',
  null,
  'active'
)
on conflict (slug) do update set
  title = excluded.title,
  short_description = excluded.short_description,
  long_description = excluded.long_description,
  price_cents = excluded.price_cents,
  vimeo_id = excluded.vimeo_id,
  vimeo_hash = excluded.vimeo_hash,
  resource_type = excluded.resource_type,
  thumbnail_url = excluded.thumbnail_url,
  stripe_payment_link = excluded.stripe_payment_link,
  status = excluded.status;

-- Single-video product: clear any leftover multi-part rows so a re-run converges.
delete from public.product_videos
where product_id = (select id from public.products where slug = 'instagram-masterclass');
