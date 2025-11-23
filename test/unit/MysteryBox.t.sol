// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test} from "forge-std/Test.sol";
import {VRFCoordinatorV2_5Mock} from "@chainlink/contracts/src/v0.8/vrf/mocks/VRFCoordinatorV2_5Mock.sol";
import {MysteryBox} from "../../src/MysteryBox.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {DeployMysteryBox} from "../../script/DeployMysteryBox.s.sol";
import {LinkToken} from "../../test/mocks/LinkToken.sol";

contract MysterBoxTest is Test {
    MysteryBox public mysteryBox;
    HelperConfig public helperConfig;

    uint256 subscriptionId;
    bytes32 keyHash;
    uint256 automationUpdateInterval;
    uint256 mysteryBoxFee;
    uint32 callbackGasLimit;
    address vrfCoordinatorV2_5;
    LinkToken link;

    uint256 public MYSTERY_BOX_FEE = 0.01 ether;
    uint256 public INTERVAL = 30;
    uint32 public CALLBACK_GAS_LIMIT = 500000;
    address public PLAYER = makeAddr("player");
    uint256 public constant STARTING_USER_BALANCE = 10 ether;
    uint256 public constant LINK_BALANCE = 100 ether;
    uint256 private constant LOCAL_CHAIN_ID = 31337;

    // deploy the contract (mysteryBox)
    // get the returns (helperConfig and mysteryBox) from the deployed contract
    // get the network config from the helper config
    // give the above variable ther values from the network config gotten
    // start a prank by pretending to be the account in the helper config
    // check if the network is a local network
    // if yes, then give the config account some mocked link to use
    // fund the subscription on the mocked vrf
    // approve the vrf to spend the mocked link on the config account
    // stop the prank

    function setUp() external {
        // deploy the mystery box
        DeployMysteryBox deployer = new DeployMysteryBox();
        // get the returns
        (mysteryBox, helperConfig) = deployer.run();
        // get the network config fromthe helper config
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();
        // give the variables values
        subscriptionId = config.subscriptionId;
        keyHash = config.keyHash;
        automationUpdateInterval = config.automationUpdateInterval;
        mysteryBoxFee = config.mysteryBoxFee;
        callbackGasLimit = config.callbackGasLimit;
        vrfCoordinatorV2_5 = config.vrfCoordinatorV2_5;
        link = LinkToken(config.link);
        // pretend to be the config account
        vm.startPrank(config.account);
        // check if we are on a local network
        if (block.chainid == LOCAL_CHAIN_ID) {
            // give the config account some link
            link.mint(config.account, LINK_BALANCE);
            // fund the subscription on the vrf mock
            VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5).fundSubscription(
                subscriptionId,
                LINK_BALANCE
            );
        }
        // approve the mocked vrf to spend the link
        link.approve(vrfCoordinatorV2_5, LINK_BALANCE);
        // stop pretending to tbe the config account
        vm.stopPrank();
    }

    function testInitialState() public {
        assertEq(mysteryBoxFee, MYSTERY_BOX_FEE);
    }
}
