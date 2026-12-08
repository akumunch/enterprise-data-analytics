-- select country,count(country) as count_country from suppliers group by country having count(country) = (select max(count_country) from (select distinct count(country) as count_country from suppliers group by country order by count_country desc offset 1)) order by count_country desc;


-- select round(avg(cast(coalesce(freight,0) as numeric)),2) as average_freight from orders;


-- select round(sum(cast(unit_price as numeric) * cast(quantity as numeric) * (1 - cast(discount as numeric))),2) from order_details; 



-- select c.company_name, count(c.company_name)
-- from orders o join customers c on o.customer_id = c.customer_id
-- group by c.customer_id having count(o.customer_id) = (select max(count_eid) from (select count(customer_id) as count_eid from orders group by customer_id));

-- select p.product_id,p.product_name 
-- from products p left join order_details o 
-- on p.product_id = o.product_id 
-- where o.product_id is null;

-- select c.company_name, 
-- round(sum(cast(unit_price as numeric) * cast(quantity as numeric) * (1 - cast(discount as numeric))),2) as sum_price
-- from customers c join orders o
-- on c.customer_id = o.customer_id
-- join order_details od ON od.order_id = o.order_id
-- group by c.customer_id having 
-- round(sum(cast(unit_price as numeric) * cast(quantity as numeric) * (1 - cast(discount as numeric))),2)
-- > (select avg(sum_price) from 
-- (select round(sum(cast(unit_price as numeric) * cast(quantity as numeric) * (1 - cast(discount as numeric))),2) 
-- as sum_price from 
-- customers c join orders o 
-- on c.customer_id = o.customer_id
-- join order_details od on 
-- o.order_id = od.order_id
-- group by c.customer_id
-- ));

-- with customer_ranks as (
--     select c.customer_id, c.company_name, c.country,
--         round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))),2) 
--         as revenue,
--         rank() over (partition by c.country order by
--             round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))),2) desc) 
--             as country_rank
--     from customers c join orders o on o.customer_id = c.customer_id
--     join order_details od on o.order_id = od.order_id
--     group by c.customer_id
-- )
-- select * from customer_ranks
-- where country_rank<=3
-- order by country, country_rank;


-- select to_char(date_trunc('month',o.order_date),'YYYY-MM') as month,
-- round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))),2) as revenue
-- from orders o join order_details od
-- ON od.order_id = o.order_id
-- group by date_trunc('month',o.order_date)
-- order by date_trunc('month',o.order_date);

-- with monthly as (
--     select to_char(date_trunc('month',o.order_date),'YYYY-MM') as month,
--     round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))),2) as revenue,
--     lag(round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))),2)) over (order by date_trunc('month', o.order_date)) as prev_revenue
--     from orders o join order_details od
--     ON od.order_id = o.order_id
--     group by date_trunc('month',o.order_date)
-- )

-- select month,round(((revenue-prev_revenue)/prev_revenue) * 100,2) as percentage_change, revenue, prev_revenue
-- from monthly
-- order by month;


begin;
update products set unit_price = 0 where product_id = 1;
select product_name, unit_price from products where product_id = 1;
rollback;
select product_name, unit_price from products where product_id = 1;