-- Q1: How many customers? → 91
select count(*) from customers;

-- Q2: How many products are discontinued? → 10
select count(*) from products where discontinued = 1;

-- Q2b: Discontinued products still in stock + total stock value → 6 products, 5477.60
select product_name, round(cast(unit_price as numeric) * units_in_stock, 2) as stock_value from products where discontinued = 1 and units_in_stock > 0;
select sum(round(cast(unit_price as numeric) * units_in_stock, 2)) as stock_value from products where discontinued = 1 and units_in_stock > 0;

-- Q3: Highest unit price (tie-safe) → Côte de Blaye, 263.5
select product_name, unit_price from products where unit_price = (select max(unit_price) from products);

-- Q3b: 2nd most expensive (tie-safe) → Thüringer Rostbratwurst, 123.79
select product_name, unit_price from products where unit_price = (select max(unit_price) from products where unit_price < (select max(unit_price) from products));

-- Q3c: 5th most expensive (tie-safe) → Carnarvon Tigers, 62.5
select product_name, unit_price from products where unit_price = (select distinct unit_price from products order by unit_price desc limit 1 offset 4);

-- Q4: Orders with ship country Germany → 122
select count(*) from orders where ship_country = 'Germany';

-- Q4b: Orders to Germany that actually shipped → 120
select count(*) from orders where lower(trim(ship_country)) = 'germany' and shipped_date is not null;

-- Q5: Suppliers from the USA → 4
select count(*) from suppliers where lower(trim(country)) = 'usa';

-- Q5b: Country with the most suppliers (tie-safe) → USA, 4
select country, count(country) as count_country from suppliers group by country having count(country) = (select max(count_country) from (select count(country) as count_country from suppliers group by country) as t);

-- Q5c: Country with the 2nd most suppliers (tie-safe) → France, Germany, 3
select country, count(country) as count_country from suppliers group by country having count(country) = (select max(count_country) from (select distinct count(country) as count_country from suppliers group by country order by count_country desc offset 1) as t) order by country;

-- Q6: Average freight per order → 78.24
select round(avg(cast(freight as numeric)), 2) as average_freight from orders;

-- Q6b: Average freight, NULL counted as 0 → 78.24 (no NULLs in Northwind)
select round(avg(cast(coalesce(freight, 0) as numeric)), 2) as average_freight from orders;

-- Q7: Total revenue after discounts → 1265793.04 (before discounts: 1354458.59)
select round(sum(cast(unit_price as numeric) * cast(quantity as numeric) * (1 - cast(discount as numeric))), 2) as total_revenue from order_details;

-- Q8: Employee with the most orders → Margaret Peacock, 156
select e.employee_id, e.first_name || ' ' || e.last_name as emp_name, count(o.employee_id) as order_count
from orders o join employees e on o.employee_id = e.employee_id
group by e.employee_id having count(o.employee_id) = (select max(order_count) from (select count(employee_id) as order_count from orders group by employee_id) as t);

-- Q9: Customer with the most orders → Save-a-lot Markets, 31
select c.company_name, count(o.customer_id) as order_count
from orders o join customers c on o.customer_id = c.customer_id
group by c.customer_id having count(o.customer_id) = (select max(order_count) from (select count(customer_id) as order_count from orders group by customer_id) as t);

-- Q10: Category with the most products → Confections, 13  [Claude-written]
select c.category_name, count(p.product_id) as product_count
from products p join categories c on p.category_id = c.category_id
group by c.category_id having count(p.product_id) = (select max(product_count) from (select count(category_id) as product_count from products group by category_id) as t);

-- Q11: Products never ordered → none (0 rows)
select p.product_id, p.product_name
from products p left join order_details od on p.product_id = od.product_id
where od.product_id is null;

-- Q12: Customers whose spend (excl. freight) > ARPPU → 30 customers
-- Ambiguity: ARPU (avg over all 91 customers) vs ARPPU (avg over the 89 who ordered). Decided: ARPPU (≈14222.39).
select c.company_name, round(sum(cast(unit_price as numeric) * cast(quantity as numeric) * (1 - cast(discount as numeric))), 2) as sum_price
from customers c join orders o on c.customer_id = o.customer_id
join order_details od on od.order_id = o.order_id
group by c.customer_id
having round(sum(cast(unit_price as numeric) * cast(quantity as numeric) * (1 - cast(discount as numeric))), 2)
> (select avg(sum_price) from (
    select round(sum(cast(unit_price as numeric) * cast(quantity as numeric) * (1 - cast(discount as numeric))), 2) as sum_price
    from customers c join orders o on c.customer_id = o.customer_id
    join order_details od on o.order_id = od.order_id
    group by c.customer_id
) as t);

-- Q13: Top 3 customers by revenue (excl. freight) in each country → 50 rows
-- Ties included: rank() (not dense_rank / row_number).
with customer_ranks as (
    select c.customer_id, c.company_name, c.country,
        round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))), 2) as revenue,
        rank() over (partition by c.country order by
            round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))), 2) desc) as country_rank
    from customers c join orders o on o.customer_id = c.customer_id
    join order_details od on o.order_id = od.order_id
    group by c.customer_id
)
select * from customer_ranks
where country_rank <= 3
order by country, country_rank;

-- Q14: Monthly revenue (by order date) + % change from previous month → 23 rows; 1996-07 NULL, 1996-08 ≈ -8.53%
-- Note: 1998-05 is a partial month (data ends 6 May 1998). The drop is not real.
with monthly as (
    select to_char(date_trunc('month', o.order_date), 'YYYY-MM') as month,
    round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))), 2) as revenue,
    lag(round(sum(cast(od.unit_price as numeric) * cast(od.quantity as numeric) * (1 - cast(od.discount as numeric))), 2)) over (order by date_trunc('month', o.order_date)) as prev_revenue
    from orders o join order_details od on od.order_id = o.order_id
    group by date_trunc('month', o.order_date)
)
select month, round((revenue - prev_revenue) / prev_revenue * 100, 2) as percentage_change, revenue, prev_revenue
from monthly
order by month;