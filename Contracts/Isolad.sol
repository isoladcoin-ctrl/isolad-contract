/**
 *Submitted for verification at BscScan.com on 2025-09-16
*/

/**
 *Submitted for verification at testnet.bscscan.com on 2025-09-11
*/

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * ISOLAD (ISLD) — Reflection token + clean Pancake/UniswapV2 integration
 *
 * Features
 * - RFI-style reflections (tax fee redistributes to holders)
 * - Separate BUY / SELL fees: liquidity / wallet / burn (+ reflection on either side)
 * - Wallet↔Wallet transfers: 0% by default
 * - Anti-whale: maxTx and maxWallet
 * - Swap & Liquify: token buckets for liq + wallet; adds LP and sends BNB to feeWallet
 * - Router switchable; pair auto-created if absent
 * - Fee lock (irreversible)
 *
 * Defaults (as requested):
 * - Supply: 1,000,000,000 ISLD (18 decimals)
 * - BUY:  tax=1%, liq=0%, burn=0%, wallet=3%  (total 4%)
 * - SELL: tax=0%, liq=1%, burn=1%, wallet=3%  (total 5%)
 * - MaxTx: 0.5%   MaxWallet: 2%
 *
 * Compile/Verify (keep identical):
 * - Compiler: 0.8.20+commit.a1b79de6
 * - Optimizer: true, runs=350
 * - viaIR: true (recommended)
 * - EVM: shanghai (or default; keep consistent)
 */

// ---- IERC20 ----
interface IERC20 {
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
    function approve(address spender, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
}

// ---- Uniswap/Pancake V2 ----
interface IUniswapV2Factory {
    function createPair(address tokenA, address tokenB) external returns (address pair);
    function getPair(address tokenA, address tokenB) external view returns (address pair);
}
interface IUniswapV2Router01 {
    function factory() external view returns (address);
    function WETH() external view returns (address);
}
interface IUniswapV2Router02 is IUniswapV2Router01 {
    function addLiquidityETH(
        address token,
        uint amountTokenDesired,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline
    ) external payable returns (uint amountToken, uint amountETH, uint liquidity);

    function swapExactTokensForETHSupportingFeeOnTransferTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external;
}

// ---- Ownable ----
abstract contract Ownable {
    error NotOwner();
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    address private _owner;
    constructor(){ _owner = msg.sender; emit OwnershipTransferred(address(0), msg.sender); }
    function owner() public view returns(address){ return _owner; }
    modifier onlyOwner(){ if(msg.sender!=_owner) revert NotOwner(); _; }
    function transferOwnership(address n) external onlyOwner { require(n!=address(0)); emit OwnershipTransferred(_owner,n); _owner=n; }
    function renounceOwnership() external onlyOwner { emit OwnershipTransferred(_owner,address(0)); _owner = address(0); }
}

contract ISOLAD is IERC20, Ownable {
    // ===== Meta =====
    string public constant name = "ISOLAD";
    string public constant symbol = "ISLD";
    uint8  public constant decimals = 18;
    address public constant DEAD = 0x000000000000000000000000000000000000dEaD;

    // ===== Supply & reflection base =====
    uint256 private constant _T_TOTAL = 1_000_000_000 * 10**18; // 1B
    uint256 private _tTotal = _T_TOTAL;
    uint256 private constant MAX = type(uint256).max;
    uint256 private _rTotal = MAX - (MAX % _T_TOTAL);
    uint256 private _tFeeTotal;

    mapping(address => uint256) private _rOwned;
    mapping(address => uint256) private _tOwned; // used only for excluded-from-reward
    mapping(address => mapping(address => uint256)) private _allowances;

    // exclude from reflection rewards
    mapping(address => bool) private _isExcluded;
    address[] private _excluded;

    // ===== Fees configuration =====
    // caps
    uint8 public constant MAX_FEE_EACH = 10;      // per component cap (10%)
    uint8 public constant MAX_BUY_TOTAL = 4;      // 4%
    uint8 public constant MAX_SELL_TOTAL = 5;     // 5%

    // BUY fees
    uint8 public buyTax   = 1; // reflections
    uint8 public buyLiq   = 0;
    uint8 public buyBurn  = 0;
    uint8 public buyWallet= 3;

    // SELL fees
    uint8 public sellTax   = 0;
    uint8 public sellLiq   = 1;
    uint8 public sellBurn  = 1;
    uint8 public sellWallet= 3;

    // active per-tx working fees
    uint8 private _tax; uint8 private _liq; uint8 private _burn; uint8 private _wal;

    bool   public feesLocked = false; event FeesLocked();

    // ===== Limits =====
    uint256 public maxTxAmount     = (_T_TOTAL * 5) / 1000; // 0.5%
    uint256 public maxWalletAmount = (_T_TOTAL * 2) / 100;  // 2%

    // ===== Router / Pair =====
    IUniswapV2Router02 public router; address public pair;
    mapping(address => bool) public automatedMarketMakerPairs;

    // ===== Fee wallet / exemptions =====
    address payable public feeWallet;
    mapping(address => bool) public isFeeExempt;

    // ===== Swap & Liquify =====
    bool private _inSwap; bool public swapAndLiquifyEnabled = true; uint256 public numTokensSellToAddToLiquidity = _T_TOTAL / 1000; // 0.1%

    // token buckets for precise processing
    uint256 private _bucketLiq;    // tokens earmarked for adding liquidity
    uint256 private _bucketWallet; // tokens to swap for BNB and send to feeWallet

    // ===== Events =====
    event SwapAndLiquify(uint256 tokensSwapped, uint256 ethReceived, uint256 tokensIntoLiquidity);
    event SwapAndLiquifyEnabled(bool enabled);
    event RouterUpdated(address indexed newRouter, address indexed newPair);
    event SetAutomatedMarketMakerPair(address indexed p, bool value);
    event BuyFeesUpdated(uint8 tax,uint8 liq,uint8 burn,uint8 wallet);
    event SellFeesUpdated(uint8 tax,uint8 liq,uint8 burn,uint8 wallet);

    modifier lockTheSwap { _inSwap=true; _; _inSwap=false; }

    constructor(address tokenOwner, address payable feeDst, address routerAddr){
        require(tokenOwner!=address(0) && feeDst!=address(0) && routerAddr!=address(0), "zero");
        feeWallet = feeDst;
        _rOwned[tokenOwner] = _rTotal;
        emit Transfer(address(0), tokenOwner, _tTotal);

        isFeeExempt[tokenOwner] = true; isFeeExempt[address(this)] = true;
        _setRouter(routerAddr);
    }

    // ===== ERC20 =====
    function totalSupply() external view returns(uint256){ return _tTotal; }
    function balanceOf(address a) public view returns(uint256){ return _isExcluded[a] ? _tOwned[a] : tokenFromReflection(_rOwned[a]); }
    function allowance(address o,address s) external view returns(uint256){ return _allowances[o][s]; }
    function approve(address s,uint256 a) external returns(bool){ _approve(msg.sender,s,a); return true; }
    function transfer(address to,uint256 a) external returns(bool){ _transfer(msg.sender,to,a); return true; }
    function transferFrom(address f,address t,uint256 a) external returns(bool){ uint256 cur=_allowances[f][msg.sender]; require(cur>=a,"allowance"); unchecked{_approve(f,msg.sender,cur-a);} _transfer(f,t,a); return true; }

    function _approve(address o,address s,uint256 a) private { require(o!=address(0)&&s!=address(0),"zero"); _allowances[o][s]=a; emit Approval(o,s,a); }

    // ===== Views (reflection) =====
    function totalFees() external view returns(uint256){ return _tFeeTotal; }
    function tokenFromReflection(uint256 rAmount) public view returns(uint256){ require(rAmount<=_rTotal,"r"); uint256 rate=_getRate(); return rAmount/rate; }

    // ===== Owner controls =====
    function setBuyFees(uint8 tax,uint8 liq,uint8 burn,uint8 wallet) external onlyOwner {
        require(!feesLocked,"locked");
        require(tax<=MAX_FEE_EACH && liq<=MAX_FEE_EACH && burn<=MAX_FEE_EACH && wallet<=MAX_FEE_EACH);
        require(tax+liq+burn+wallet <= MAX_BUY_TOTAL, "buy>cap");
        buyTax=tax; buyLiq=liq; buyBurn=burn; buyWallet=wallet; emit BuyFeesUpdated(tax,liq,burn,wallet);
    }
    function setSellFees(uint8 tax,uint8 liq,uint8 burn,uint8 wallet) external onlyOwner {
        require(!feesLocked,"locked");
        require(tax<=MAX_FEE_EACH && liq<=MAX_FEE_EACH && burn<=MAX_FEE_EACH && wallet<=MAX_FEE_EACH);
        require(tax+liq+burn+wallet <= MAX_SELL_TOTAL, "sell>cap");
        sellTax=tax; sellLiq=liq; sellBurn=burn; sellWallet=wallet; emit SellFeesUpdated(tax,liq,burn,wallet);
    }
    function lockFeesForever() external onlyOwner { feesLocked = true; emit FeesLocked(); }

    function setMaxTxBps(uint16 bps) external onlyOwner { require(bps>=1&&bps<=10000); maxTxAmount = (_tTotal*bps)/10000; }
    function setMaxWalletBps(uint16 bps) external onlyOwner { require(bps>=1&&bps<=10000); maxWalletAmount = (_tTotal*bps)/10000; }

    function setFeeWallet(address payable w) external onlyOwner { require(w!=address(0)); feeWallet=w; }
    function setFeeExempt(address a,bool v) external onlyOwner { isFeeExempt[a]=v; }

    function setSwapAndLiquifyEnabled(bool en) external onlyOwner { swapAndLiquifyEnabled=en; emit SwapAndLiquifyEnabled(en);} 
    function setNumTokensSellToAddToLiquidity(uint256 amt) external onlyOwner { require(amt>0); numTokensSellToAddToLiquidity=amt; }

    // reflection reward exclusions (optional for pair/burn)
    function excludeFromReward(address a) external onlyOwner { require(!_isExcluded[a]); if(_rOwned[a]>0){ _tOwned[a]=tokenFromReflection(_rOwned[a]); } _isExcluded[a]=true; _excluded.push(a); }
    function includeInReward(address a) external onlyOwner { require(_isExcluded[a]); for(uint i=0;i<_excluded.length;i++){ if(_excluded[i]==a){ _excluded[i]=_excluded[_excluded.length-1]; _excluded.pop(); break; } } _tOwned[a]=0; _isExcluded[a]=false; }

    // ---- Router / Pair mgmt ----
    function updateRouter(address newRouter) external onlyOwner { _setRouter(newRouter); }
    function setAutomatedMarketMakerPair(address p,bool v) external onlyOwner { _setAutomatedMarketMakerPair(p,v); }

    function _setRouter(address newRouter) internal { require(newRouter!=address(0),"zeroRouter"); IUniswapV2Router02 r=IUniswapV2Router02(newRouter); address newPair=IUniswapV2Factory(r.factory()).getPair(address(this), r.WETH()); if(newPair==address(0)){ newPair=IUniswapV2Factory(r.factory()).createPair(address(this), r.WETH()); } router=r; pair=newPair; _setAutomatedMarketMakerPair(newPair,true); emit RouterUpdated(newRouter,newPair); }
    function _setAutomatedMarketMakerPair(address p,bool v) internal { automatedMarketMakerPairs[p]=v; emit SetAutomatedMarketMakerPair(p,v); }

    // ===== Core transfer =====
    function _transfer(address f,address t,uint256 amount) private {
        require(f!=address(0)&&t!=address(0),"zero"); require(amount>0,"amount");
        if(f!=owner() && t!=owner()){
            require(amount<=maxTxAmount,"maxTx");
            if(!automatedMarketMakerPairs[t]){ // wallet receive
                uint256 bal=balanceOf(t); require(bal+amount<=maxWalletAmount,"maxWallet");
            }
        }

        // trigger processing on sell
        uint256 contractTokenBalance = balanceOf(address(this));
        if(contractTokenBalance>maxTxAmount) contractTokenBalance=maxTxAmount;
        bool overMin = contractTokenBalance>=numTokensSellToAddToLiquidity;
        if(overMin && !_inSwap && automatedMarketMakerPairs[t] && swapAndLiquifyEnabled){ _processBuckets(); }

        bool isBuy  = automatedMarketMakerPairs[f];
        bool isSell = automatedMarketMakerPairs[t];

        if(isFeeExempt[f] || isFeeExempt[t]){ _tax=0; _liq=0; _burn=0; _wal=0; }
        else if(isBuy){ _tax=buyTax; _liq=buyLiq; _burn=buyBurn; _wal=buyWallet; }
        else if(isSell){ _tax=sellTax; _liq=sellLiq; _burn=sellBurn; _wal=sellWallet; }
        else { _tax=0; _liq=0; _burn=0; _wal=0; }

        _tokenTransfer(f,t,amount, (_tax+_liq+_burn+_wal)>0 );
    }

    // ===== Swap & Liquify processing =====
    function _processBuckets() private lockTheSwap {
        uint256 contractBal = balanceOf(address(this));
        uint256 tokensForWallet = _bucketWallet;
        if(tokensForWallet>contractBal) tokensForWallet=contractBal;
        if(tokensForWallet>0){
            uint256 before = address(this).balance; _swapTokensForBNB(tokensForWallet, address(this)); uint256 gained = address(this).balance - before; if(gained>0) payable(feeWallet).transfer(gained);
            _bucketWallet -= tokensForWallet; contractBal = balanceOf(address(this));
        }
        uint256 tokensForLiq = _bucketLiq; if(tokensForLiq>contractBal) tokensForLiq=contractBal;
        if(tokensForLiq>0){ uint256 half=tokensForLiq/2; uint256 otherHalf=tokensForLiq-half; uint256 before=address(this).balance; _swapTokensForBNB(half,address(this)); uint256 gained=address(this).balance-before; _addLiquidity(otherHalf,gained); emit SwapAndLiquify(half,gained,otherHalf); _bucketLiq -= tokensForLiq; }
    }

    function _swapTokensForBNB(uint256 amount,address toAddr) private { if(amount==0) return; address[] memory path = new address[](2); path[0]=address(this); path[1]=router.WETH(); _approve(address(this), address(router), amount); router.swapExactTokensForETHSupportingFeeOnTransferTokens(amount,0,path,toAddr,block.timestamp); }
    function _addLiquidity(uint256 tokenAmount,uint256 ethAmount) private { if(tokenAmount==0||ethAmount==0) return; _approve(address(this),address(router),tokenAmount); router.addLiquidityETH{value: ethAmount}(address(this),tokenAmount,0,0,owner(),block.timestamp); }

    // ===== Reflection internals =====
    function _reflectFee(uint256 rFee,uint256 tFee) private { _rTotal -= rFee; _tFeeTotal += tFee; }
    function _getValues(uint256 tAmount) private view returns(uint256 rAmount,uint256 rTransferAmount,uint256 rFee,uint256 tTransferAmount,uint256 tFee,uint256 tOther){
        tFee   = (tAmount*_tax)/100; // reflection tax
        tOther = (tAmount*(_liq + _burn + _wal))/100; // non-reflection fees
        tTransferAmount = tAmount - tFee - tOther;
        uint256 rate=_getRate();
        rAmount = tAmount*rate; rFee = tFee*rate; uint256 rOther=tOther*rate;
        rTransferAmount = rAmount - rFee - rOther;
    }
    function _getRate() private view returns(uint256){ (uint256 rSupply,uint256 tSupply)=_getCurrentSupply(); return rSupply/tSupply; }
    function _getCurrentSupply() private view returns(uint256 rSupply,uint256 tSupply){ rSupply=_rTotal; tSupply=_tTotal; for(uint i=0;i<_excluded.length;i++){ address a=_excluded[i]; uint256 rO=_rOwned[a]; uint256 tO=_tOwned[a]; if(rO>rSupply || tO>tSupply) return (_rTotal,_tTotal); rSupply-=rO; tSupply-=tO; } if(rSupply<_rTotal/_tTotal) return (_rTotal,_tTotal); return (rSupply,tSupply); }

    function _take(address to,uint256 tAmount) private { if(tAmount==0) return; uint256 rate=_getRate(); uint256 rAmount=tAmount*rate; _rOwned[to] += rAmount; if(_isExcluded[to]) _tOwned[to] += tAmount; }

    function _tokenTransfer(address s,address r,uint256 tAmount,bool takeFee) private {
        (uint256 rAmount,uint256 rTransferAmount,uint256 rFee,uint256 tTransferAmount,uint256 tFee,uint256 tOther) = takeFee ? _getValues(tAmount) : _getValuesNoFee(tAmount);
        // split tOther into components for buckets
        uint256 tLiq = takeFee ? (tAmount*_liq)/100 : 0;
        uint256 tWal = takeFee ? (tAmount*_wal)/100 : 0;
        uint256 tBurn= takeFee ? (tAmount*_burn)/100: 0;

        _rOwned[s] -= rAmount;
        _rOwned[r] += rTransferAmount;
        if(_isExcluded[s]) _tOwned[s] -= tAmount;
        if(_isExcluded[r]) _tOwned[r] += tTransferAmount;
        emit Transfer(s,r,tTransferAmount);

        // take other fees
        if(tOther>0){ _take(address(this), tLiq + tWal); _bucketLiq += tLiq; _bucketWallet += tWal; if(tBurn>0){ _take(DEAD, tBurn); emit Transfer(s,DEAD,tBurn); } }
        // reflect fee
        if(tFee>0) _reflectFee(rFee, tFee);
    }

    function _getValuesNoFee(uint256 tAmount) private view returns(uint256 rAmount,uint256 rTransferAmount,uint256 rFee,uint256 tTransferAmount,uint256 tFee,uint256 tOther){ tFee=0; tOther=0; tTransferAmount=tAmount; uint256 rate=_getRate(); rAmount=tAmount*rate; rFee=0; rTransferAmount=rAmount; }

    // ===== Admin rescue =====
    function recoverBEP20(address token,uint256 amt) external onlyOwner { require(token!=address(this)); IERC20(token).transfer(owner(),amt);}    
    receive() external payable {}
}