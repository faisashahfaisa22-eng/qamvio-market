-- Initial top-level marketplace categories for Afghanistan.
-- Idempotent: safe to run more than once.
with seed(name_en, name_ps, name_fa, name_ur) as (
  values
    ('Electronics', 'برېښنايي توکي', 'لوازم الکترونیکی', 'الیکٹرانکس'),
    ('Fashion & Clothing', 'جامې او فېشن', 'پوشاک و مد', 'کپڑے اور فیشن'),
    ('Home & Kitchen', 'کور او پخلنځی', 'خانه و آشپزخانه', 'گھر اور باورچی خانہ'),
    ('Groceries & Food', 'خوراکي توکي', 'مواد غذایی', 'گروسری اور خوراک'),
    ('Beauty & Personal Care', 'ښکلا او شخصي پاملرنه', 'زیبایی و مراقبت شخصی', 'خوبصورتی اور ذاتی نگہداشت'),
    ('Health & Wellness', 'روغتیا او هوساینه', 'صحت و تندرستی', 'صحت اور تندرستی'),
    ('Baby & Kids', 'د ماشومانو توکي', 'لوازم کودک', 'بچوں کی اشیاء'),
    ('Sports & Outdoors', 'سپورټ او بهرني فعالیتونه', 'ورزش و فضای باز', 'کھیل اور بیرونی سرگرمیاں'),
    ('Automotive', 'د موټرو لوازم', 'لوازم موتر', 'گاڑیوں کے لوازمات'),
    ('Books & Stationery', 'کتابونه او قرطاسیه', 'کتاب و لوازم‌التحریر', 'کتابیں اور اسٹیشنری')
)
insert into public.categories (name_en, name_ps, name_fa, name_ur, is_active)
select s.name_en, s.name_ps, s.name_fa, s.name_ur, true
from seed s
where not exists (
  select 1
  from public.categories c
  where lower(c.name_en) = lower(s.name_en)
);
