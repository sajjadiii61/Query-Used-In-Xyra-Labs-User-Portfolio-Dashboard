WITH
  All_deposits AS (
    SELECT
      block_timestamp::DATE AS DATE,
      EVENT_DATA:deposit_amount / pow(10, 6) AS deposit_amount_usdt,
      EVENT_DATA:profile_address AS profile_address,
      EVENT_DATA:user_address AS user_address
    FROM
      Core.FACT_EVENTS
    WHERE
      block_timestamp::DATE >= '2025-04-30'
      AND success = TRUE
      AND EVENT_MODULE = 'perpetual_core'
      AND EVENT_RESOURCE = 'DepositToTradeEvent'
      AND EVENT_ADDRESS = '0x7a38039fffd016adcac2c53795ee49325e5ec6fddf3bf02651c09f9a583655a6'
      AND event_data:profile_address = '0x3fede38352dbec8b2c20b6abe9ba6151e440772ed66e0680cf6156c6d686bd37'
  ),
  perp_user_addresses AS (
    SELECT
      sender AS executor_address,
      PAYLOAD:arguments[1] AS user_address,
      b.profile_address
    FROM
      Core.FACT_TRANSACTIONS a
      INNER JOIN All_deposits b ON a.PAYLOAD:arguments[1] = b.user_address
    WHERE
      split(PAYLOAD_FUNCTION, '::') [0] = '0xce2a2c7a0154eec98dd9bb8ac2d70d2259737008870b6295d61521eb6e11a04c'
      AND success
      AND block_timestamp::DATE >= '2025-04-30'
    QUALIFY
      row_number() over (
        PARTITION BY
          sender
        ORDER BY
          block_timestamp::DATE
      ) = 1
  ),
  -- ====================== MARKET ORDERS ======================
  market_orders_tab AS (
    SELECT
      tx_hash,
      to_timestamp(event_data:timestamp) AS order_timestamp,
      event_data:profile_address AS profile_address,
      event_data:leverage AS leverage,
      CASE
        WHEN event_data:market_id::int = 14 THEN 'APT-PERP'
        WHEN event_data:market_id::int = 31 THEN 'SOL-PERP'
        WHEN event_data:market_id::int = 15 THEN 'BTC-PERP'
        WHEN event_data:market_id::int = 16 THEN 'ETH-PERP'
        ELSE event_data:market_id
      END AS Market,
      CASE
        WHEN event_data:order_type::int = 1 THEN 'Open Long'
        WHEN event_data:order_type::int = 3 THEN 'Add Margin In Long Order'
        WHEN event_data:order_type::int = 5 THEN 'Close Part Of Order In Long Order'
        WHEN event_data:order_type::int = 7 THEN 'Exit Long'
        WHEN event_data:order_type::int = 2 THEN 'Open Short'
        WHEN event_data:order_type::int = 4 THEN 'Add Margin In Short Order'
        WHEN event_data:order_type::int = 6 THEN 'Close Part Of Order In Short Order'
        WHEN event_data:order_type::int = 8 THEN 'Exit Short'
        ELSE event_data:order_type
      END AS Direction,
      CASE
        WHEN event_data:market_id::int = 14 THEN event_data:price / pow(10, 11)::FLOAT
        WHEN event_data:market_id::int = 31 THEN event_data:price / pow(10, 10)::FLOAT
        WHEN event_data:market_id::int = 15 THEN event_data:price / pow(10, 8)::FLOAT
        WHEN event_data:market_id::int = 16 THEN event_data:price / pow(10, 9)::FLOAT
        ELSE event_data:price::FLOAT
      END AS price,
      CASE
        WHEN event_data:market_id::int = 14 THEN event_data:size / pow(10, 3)::FLOAT
        WHEN event_data:market_id::int = 31 THEN event_data:size / pow(10, 2)::FLOAT
        WHEN event_data:market_id::int = 15 THEN event_data:size / pow(10, 5)::FLOAT
        WHEN event_data:market_id::int = 16 THEN event_data:size / pow(10, 4)::FLOAT
        ELSE event_data:size::FLOAT
      END AS size,
      event_data:trade_id AS trade_id,
      event_data:user_collateral / pow(10, 14) AS user_collateral_usd
    FROM
      core.FACT_EVENTS
    WHERE
      block_timestamp::DATE >= '2025-04-30'
      AND EVENT_ADDRESS = '0x7a38039fffd016adcac2c53795ee49325e5ec6fddf3bf02651c09f9a583655a6'
      AND EVENT_RESOURCE = 'MarketOrderEvent'
      AND event_data:profile_address = '0x3fede38352dbec8b2c20b6abe9ba6151e440772ed66e0680cf6156c6d686bd37'
      AND success
  ),

  Stop_loss_and_Take_Profit_for_market_orders_tab AS (
    SELECT
      to_timestamp(event_data:timestamp) AS order_timestamp,
      event_data:profile_address AS profile_address,
      event_data:leverage AS leverage,
      CASE
        WHEN event_data:market_id::int = 14 THEN 'APT-PERP'
        WHEN event_data:market_id::int = 31 THEN 'SOL-PERP'
        WHEN event_data:market_id::int = 15 THEN 'BTC-PERP'
        WHEN event_data:market_id::int = 16 THEN 'ETH-PERP'
        ELSE event_data:market_id
      END AS Market,
      CASE
        WHEN event_data:order_type::int = 14 THEN 'SL In Short Positions'
        WHEN event_data:order_type::int = 13 THEN 'SL In Long Positions'
        WHEN event_data:order_type::int = 12 THEN 'TP In Short Positions'
        WHEN event_data:order_type::int = 11 THEN 'TP In Long Positions'
        ELSE event_data:order_type
      END AS Direction,
      CASE
        WHEN event_data:market_id::int = 14 THEN event_data:size / pow(10, 3)::FLOAT
        WHEN event_data:market_id::int = 31 THEN event_data:size / pow(10, 2)::FLOAT
        WHEN event_data:market_id::int = 15 THEN event_data:size / pow(10, 5)::FLOAT
        WHEN event_data:market_id::int = 16 THEN event_data:size / pow(10, 4)::FLOAT
        ELSE event_data:size::FLOAT
      END AS size,
      CASE
        WHEN event_data:market_id::int = 14 THEN event_data:trigger_price / pow(10, 3)::FLOAT
        WHEN event_data:market_id::int = 31 THEN event_data:trigger_price / pow(10, 2)::FLOAT
        WHEN event_data:market_id::int = 15 THEN event_data:trigger_price::FLOAT
        WHEN event_data:market_id::int = 16 THEN event_data:trigger_price / pow(10, 1)::FLOAT
        ELSE event_data:trigger_price::FLOAT
      END AS trigger_price,
      event_data:trade_id AS trade_id
    FROM
      core.FACT_EVENTS
    WHERE
      block_timestamp::DATE >= '2025-04-30'
      AND EVENT_ADDRESS = '0xc0deb00c405f84c85dc13442e305df75d1288100cdd82675695f6148c7ece51c'
      AND EVENT_RESOURCE IN ('StopLossEvent', 'TakeProfitEvent')
      AND event_data:profile_address = '0x3fede38352dbec8b2c20b6abe9ba6151e440772ed66e0680cf6156c6d686bd37'
      AND success
  ),

    -- ====================== Current Price ======================
  current_price_markets AS (
    SELECT
      Market,
      split(Market, '-') [0] AS token,
      price
    FROM
      market_orders_tab
    QUALIFY
      row_number() over (
        PARTITION BY
          Market
        ORDER BY
          order_timestamp desc
      ) = 1
  ),
  -- ====================== LIMIT ORDERS ======================
  Limit_orders_tab AS (
    SELECT
      to_timestamp(event_data:timestamp) AS order_timestamp,
      event_data:profile_address AS profile_address,
      event_data:leverage AS leverage,
      CASE
        WHEN event_data:market_id::int = 14 THEN 'APT-PERP'
        WHEN event_data:market_id::int = 31 THEN 'SOL-PERP'
        WHEN event_data:market_id::int = 15 THEN 'BTC-PERP'
        WHEN event_data:market_id::int = 16 THEN 'ETH-PERP'
        ELSE event_data:market_id
      END AS Market,
      CASE
        WHEN event_data:order_type::int = 1 THEN 'Limit: Open Long'
        WHEN event_data:order_type::int = 2 THEN 'Limit: Open Short'
        WHEN event_data:order_type::int = 5 THEN 'Limit: Close Part Of Order In Long Order'
        WHEN event_data:order_type::int = 6 THEN 'Limit: Close Part Of Order In Short Order'
        WHEN event_data:order_type::int = 7 THEN 'Limit: Exit Long'
        WHEN event_data:order_type::int = 8 THEN 'Limit: Exit Short'
        ELSE event_data:order_type
      END AS Direction,
      event_data:price / pow(10, 10)::FLOAT AS price_usdt,
      CASE
        WHEN event_data:market_id::int = 14 THEN event_data:size / pow(10, 3)::FLOAT
        WHEN event_data:market_id::int = 31 THEN event_data:size / pow(10, 2)::FLOAT
        WHEN event_data:market_id::int = 15 THEN event_data:size / pow(10, 5)::FLOAT
        WHEN event_data:market_id::int = 16 THEN event_data:size / pow(10, 4)::FLOAT
        ELSE event_data:size::FLOAT
      END AS size,
      event_data:user_collateral / pow(10, 14) AS user_collateral_usd,
      event_data:trade_id AS trade_id,
      event_data:order_id AS order_id
    FROM
      core.FACT_EVENTS
    WHERE
      block_timestamp::DATE >= '2025-04-30'
      AND EVENT_ADDRESS = '0x7a38039fffd016adcac2c53795ee49325e5ec6fddf3bf02651c09f9a583655a6'
      AND EVENT_RESOURCE = 'LimitOrderEvent'
      AND event_data:profile_address = '0x3fede38352dbec8b2c20b6abe9ba6151e440772ed66e0680cf6156c6d686bd37'
      AND success
  ),
  Stop_loss_and_Take_Profit_for_Limit_orders_tab AS (
    SELECT
      to_timestamp(event_data:timestamp) AS order_timestamp,
      event_data:profile_address AS profile_address,
      event_data:leverage AS leverage,
      CASE
        WHEN event_data:market_id::int = 14 THEN 'APT-PERP'
        WHEN event_data:market_id::int = 31 THEN 'SOL-PERP'
        WHEN event_data:market_id::int = 15 THEN 'BTC-PERP'
        WHEN event_data:market_id::int = 16 THEN 'ETH-PERP'
        ELSE event_data:market_id
      END AS Market,
      CASE
        WHEN event_data:order_type::int = 14 THEN 'SL In Short Positions'
        WHEN event_data:order_type::int = 13 THEN 'SL In Long Positions'
        WHEN event_data:order_type::int = 12 THEN 'TP In Short Positions'
        WHEN event_data:order_type::int = 11 THEN 'TP In Long Positions'
        ELSE event_data:order_type
      END AS Direction,
      CASE
        WHEN event_data:market_id::int = 14 THEN event_data:size / pow(10, 3)::FLOAT
        WHEN event_data:market_id::int = 31 THEN event_data:size / pow(10, 2)::FLOAT
        WHEN event_data:market_id::int = 15 THEN event_data:size / pow(10, 5)::FLOAT
        WHEN event_data:market_id::int = 16 THEN event_data:size / pow(10, 4)::FLOAT
        ELSE event_data:size::FLOAT
      END AS size,
      CASE
        WHEN event_data:market_id::int = 14 THEN event_data:trigger_price / pow(10, 3)::FLOAT
        WHEN event_data:market_id::int = 31 THEN event_data:trigger_price / pow(10, 2)::FLOAT
        WHEN event_data:market_id::int = 15 THEN event_data:trigger_price::FLOAT
        WHEN event_data:market_id::int = 16 THEN event_data:trigger_price / pow(10, 1)::FLOAT
        ELSE event_data:trigger_price::FLOAT
      END AS trigger_price,
      event_data:trade_id AS trade_id
    FROM
      core.FACT_EVENTS
    WHERE
      block_timestamp::DATE >= '2025-04-30'
      AND EVENT_ADDRESS = '0x7a38039fffd016adcac2c53795ee49325e5ec6fddf3bf02651c09f9a583655a6'
      AND EVENT_RESOURCE IN ('StopLossEvent', 'TakeProfitEvent')
      AND event_data:profile_address = '0x3fede38352dbec8b2c20b6abe9ba6151e440772ed66e0680cf6156c6d686bd37'
      AND success
  ),
  Cancel_Limit_Order_Tab AS (
    SELECT
      to_timestamp(event_data:timestamp) AS order_timestamp,
      event_data:profile_address AS profile_address,
      CASE
        WHEN event_data:market_id::int = 14 THEN 'APT-PERP'
        WHEN event_data:market_id::int = 31 THEN 'SOL-PERP'
        WHEN event_data:market_id::int = 15 THEN 'BTC-PERP'
        WHEN event_data:market_id::int = 16 THEN 'ETH-PERP'
        ELSE event_data:market_id
      END AS Market,
      CASE
        WHEN event_data:order_type::int = 1 THEN 'Limit: Open Long'
        WHEN event_data:order_type::int = 2 THEN 'Limit: Open Short'
        WHEN event_data:order_type::int = 5 THEN 'Limit: Close Part Of Order In Long Order'
        WHEN event_data:order_type::int = 6 THEN 'Limit: Close Part Of Order In Short Order'
        WHEN event_data:order_type::int = 7 THEN 'Limit: Exit Long'
        WHEN event_data:order_type::int = 8 THEN 'Limit: Exit Short'
        ELSE event_data:order_type
      END AS Direction,
      event_data:order_id AS order_id
    FROM
      core.FACT_EVENTS
    WHERE
      block_timestamp::DATE >= '2025-04-30'
      AND EVENT_ADDRESS = '0x7a38039fffd016adcac2c53795ee49325e5ec6fddf3bf02651c09f9a583655a6'
      AND EVENT_RESOURCE = 'CancelOrderEvent'
      AND event_data:profile_address = '0x3fede38352dbec8b2c20b6abe9ba6151e440772ed66e0680cf6156c6d686bd37'
      AND success
  ),

  -- ======================  Realized PnL ======================
  -- ======================  Realized PnL ======================

   RealizedPnL_tab as (
select 
event_data:loss/pow(10,6) as loss_amount_usdt,
      CASE
        WHEN event_data:market_id::int = 14 THEN 'APT-PERP'
        WHEN event_data:market_id::int = 31 THEN 'SOL-PERP'
        WHEN event_data:market_id::int = 15 THEN 'BTC-PERP'
        WHEN event_data:market_id::int = 16 THEN 'ETH-PERP'
        ELSE event_data:market_id
      END AS Market,
event_data:profit/pow(10,6) as profit_amount_usdt,
      CASE
        WHEN event_data:market_id::int = 14 THEN event_data:size / pow(10, 3)::FLOAT
        WHEN event_data:market_id::int = 31 THEN event_data:size / pow(10, 2)::FLOAT
        WHEN event_data:market_id::int = 15 THEN event_data:size / pow(10, 5)::FLOAT
        WHEN event_data:market_id::int = 16 THEN event_data:size / pow(10, 4)::FLOAT
        ELSE event_data:size::FLOAT
      END AS size,
event_data:taker_fee/pow(10,6) as taker_fee_amount_usdt,
to_timestamp(event_data:timestamp) as pnl_time,
event_data:trade_id as trade_id,
event_data:user_address as profile_address

from  core.FACT_EVENTS
where event_address ='0x7a38039fffd016adcac2c53795ee49325e5ec6fddf3bf02651c09f9a583655a6'
and EVENT_RESOURCE = 'RealizedPnLEvent'
and event_data:user_address = '0xb493522063fb3081b752c73d8ec2ea7ac703010519a79fc196ed71c87835a7f9'
--and  tx_hash = '0x8ddeeff946c1d2d84aa4d1fa8eda6d08818e785a396e83e1684457a2df0194b6'
order by trade_id desc
) 
