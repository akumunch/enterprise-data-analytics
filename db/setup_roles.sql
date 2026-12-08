create role app_readonly login password 'CHANGE_ME';
grant connect on database northwind to app_readonly;
grant usage on schema public to app_readonly;
grant select on all tables in schema public to app_readonly;
alter default privileges in schema public grant select on tables to app_readonly;