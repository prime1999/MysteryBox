// SPDX-License-Identifier: MIT

pragma solidity ^0.8.19;

import {Script, console2} from "forge-std/Script.sol";
import {VRFCoordinatorV2Mock} from ".././lib/chainlink-brownie-contracts/contracts/src/v0.8/vrf/mocks/VRFCoordinatorV2Mock.sol";
import {LinkToken} from "../test/mocks/LinkToken.sol";

contract HelperConfig is Script {
    // write the function to use to get a network config based on its chainId
    // write the function for the sepolia and the local network config

    /////////////////////////////////----------------/////////////////////////////////////////////////
    error HelperConfig__InvalidChainId();
    // The network config struct
    struct NetworkConfig {
        uint64 subscriptionId;
        bytes32 keyHash;
        uint256 automationUpdateInterval;
        uint256 mysteryBoxFee;
        uint32 callbackGasLimit;
        address vrfCoordinatorV2_5;
        address link;
        address account;
    }

    uint256 private constant ETH_SEPOLIA_CHAIN_ID = 11155111;
    uint256 public constant LOCAL_CHAIN_ID = 31337;
    uint96 public constant MOCK_BASE_FEE = 0.25 ether;
    uint96 public constant MOCK_GAS_PRICE_LINK = 1e9;
    address public constant FOUNDRY_DEFAULT_SENDER =
        0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;
    // The variable for the local network config
    NetworkConfig public localNetworkConfig;
    // map a chainId to its network config
    mapping(uint256 chainId => NetworkConfig) networkConfigs;

    constructor() {
        // This constructor is for when deployed on sepolia
        networkConfigs[ETH_SEPOLIA_CHAIN_ID] = getSepoliaEthConfig();
    }

    // function for the deploy contract or any other contract to get the network the,
    // contract is deployed on
    function getConfig() public returns (NetworkConfig memory) {
        return getConfigByChainId(block.chainid);
    }

    // function to use to set the network config later on
    function setConfig(
        uint256 chainId,
        NetworkConfig memory networkConfig
    ) public {
        networkConfigs[chainId] = networkConfig;
    }

    function getConfigByChainId(
        uint256 chainId
    ) public returns (NetworkConfig memory) {
        //check if a network config is already on
        if (networkConfigs[chainId].vrfCoordinatorV2_5 != address(0)) {
            return networkConfigs[chainId];
        } else if (chainId == LOCAL_CHAIN_ID) {
            return getOrcreateAnvilConfig();
        } else {
            revert HelperConfig__InvalidChainId();
        }
    }

    //function for the sepolia
    function getSepoliaEthConfig()
        public
        pure
        returns (NetworkConfig memory sepoliaNetworkConfig)
    {
        sepoliaNetworkConfig = NetworkConfig({
            subscriptionId: 1893,
            keyHash: 0x787d74caea10b2b357790d5b5247c2f63d1d91572a9846f780606e4d953677ae,
            automationUpdateInterval: 30, // 30 seconds
            mysteryBoxFee: 0.01 ether,
            callbackGasLimit: 500000, // 500,000 gas
            vrfCoordinatorV2_5: 0x9DdfaCa8183c41ad55329BdeeD9F6A8d53168B1B,
            link: 0x779877A7B0D9E8603169DdbD7836e478b4624789,
            account: 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
        });
    }

    // function to get or create a local network config
    function getOrcreateAnvilConfig() public returns (NetworkConfig memory) {
        // check if the local network config is alreday in use
        if (localNetworkConfig.vrfCoordinatorV2_5 != address(0)) {
            // if yes, then return the local config
            return localNetworkConfig;
        }
        // if no, create a new mock VRF to use locally
        vm.startBroadcast();
        VRFCoordinatorV2Mock vrfCoordinatorV2_5Mock = new VRFCoordinatorV2Mock(
            MOCK_BASE_FEE,
            MOCK_GAS_PRICE_LINK
        );
        // deploy the mock link token
        LinkToken link = new LinkToken();
        // create a subscription id and get its id
        uint64 subscriptionId = vrfCoordinatorV2_5Mock.createSubscription();
        vm.stopBroadcast();
        // then use the subId to create the new local netowrk config
        localNetworkConfig = NetworkConfig({
            subscriptionId: subscriptionId,
            keyHash: 0x474e34a077df58807dbe9c96d3c009b23b3c6d0cce433e59bbf5b34f823bc56c,
            automationUpdateInterval: 30, // 30 seconds
            mysteryBoxFee: 0.01 ether,
            callbackGasLimit: 500000, // 500,000 gas
            vrfCoordinatorV2_5: address(vrfCoordinatorV2_5Mock),
            link: address(link),
            account: FOUNDRY_DEFAULT_SENDER
        });
        // give the account on the local network 100eth
        vm.deal(localNetworkConfig.account, 100 ether);
        return localNetworkConfig;
    }
}
