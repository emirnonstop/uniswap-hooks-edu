# Gas Price Dynamic Fee

Dynamic Fee Hooks:
-> they are a type of hook that allow you to modify the swap fees/ LP fees that are being charged at any point

Core Idea: 
-> as gas price increases onchain, decrease swap fees
-> as gas price decreases onchain, increase swap fees

Rotate around some sort of "base fees"

|MIN_FEE <--------------------|BASE FEE| --------------------->MAX_FEE|

we're gonna keep it fairly simple, it is proof of concept

# How do dynamic fees work ?
There's a property called 'lpFee' that exists in 'Pool.State.Slot0'.
There's only two ways to change this: 

1. a function called "UpdateDynamicLPFee' that is available to the 'PoolManager = Hook'
2. we can return a new LP fee value from inside 'beforeSwap' hook, and this applies the new fees only to that currennt swap

# Mechanism Design

Q. how do we track increase or decrease in gas price? 

there isnt a way to fetch the "average" gas price onchain in a certain time period.

we're going to build a VERY BASIC average gas-price tracker as part of out code 

> we can only really track gas price of txns that are coming to our hook
> it will track those txns and update an internal moving average gas price value

---
Q. how do we decide how much to increase or decrease the swap fee based on how far away the "current" gas price is from our "average" gas price 

if current_gas_price > 110% of average_gas_price { 
    charge swap fees = base_fee / 2;
} 
else if current_gas_price < 90% of average_gas_price { 
    charge swap fees = base_fee * 2;
}
else { 
    charge swap fees = base_fee
}

# Flow

`beforeInitialize`
-> make sure that the pool being initialized supports dynamic fees

`beforeSwap`
-> we will look at the gas price paid for the swap, and then change the swap fees being charged

`afterSwap`
-> we will update our internal moving average gas price tracker to take into account the gas price paid by 
