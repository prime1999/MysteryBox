// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test, console2} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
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
    address public PLAYER2 = makeAddr("player2");
    address public PLAYER3 = makeAddr("player3");
    address public PLAYER4 = makeAddr("player4");
    uint256 public constant STARTING_USER_BALANCE = 10 ether;
    uint96 public constant LINK_BALANCE = 100 ether;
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
        // Deploy the MysteryBox
        DeployMysteryBox deployer = new DeployMysteryBox();
        (mysteryBox, helperConfig) = deployer.run();
        // Give the player some ETH
        vm.deal(PLAYER, STARTING_USER_BALANCE);
        vm.deal(PLAYER2, STARTING_USER_BALANCE);
        vm.deal(PLAYER3, STARTING_USER_BALANCE);
        vm.deal(PLAYER4, STARTING_USER_BALANCE);
        // Get the network config
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();
        // Set variables for convenience
        subscriptionId = config.subscriptionId;
        keyHash = config.keyHash;
        automationUpdateInterval = config.automationUpdateInterval;
        mysteryBoxFee = config.mysteryBoxFee;
        callbackGasLimit = config.callbackGasLimit;
        vrfCoordinatorV2_5 = config.vrfCoordinatorV2_5;
        link = LinkToken(config.link);
        // Pretend to be the config account for sending requests in tests
        vm.startPrank(config.account);

        // If using local network, deploy VRF mock if needed
        if (block.chainid == LOCAL_CHAIN_ID) {
            link.mint(msg.sender, LINK_BALANCE);
            VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5).fundSubscription(
                subscriptionId,
                LINK_BALANCE
            );
        }
        link.approve(vrfCoordinatorV2_5, LINK_BALANCE);
        vm.stopPrank();
    }

    // ---------------------------------------------------------------------
    // Helper utilities for tests
    // ---------------------------------------------------------------------
    function advanceTimeAndUpkeep() internal {
        // record logs so we can read the requestId emitted by performUpkeep
        vm.recordLogs();

        // move time forward past the interval and advance a block
        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);

        // call performUpkeep (this will emit the VRF request event)
        mysteryBox.performUpkeep("");
    }

    /// @dev finds the last VRF requestId from logs recorded by vm.recordLogs()
    function _getLastRequestIdFromRecordedLogs() internal returns (uint256) {
        Vm.Log[] memory logs = vm.getRecordedLogs();
        // scan logs for any topics[1] present and return the first non-zero requestId found.
        // The exact index may vary depending on ordering, so scan from the end to be robust.
        for (uint256 i = logs.length; i > 0; i--) {
            Vm.Log memory l = logs[i - 1];
            if (l.topics.length >= 2) {
                uint256 possible = uint256(l.topics[1]);
                if (possible != 0) {
                    return possible;
                }
            }
        }
        revert("No VRF requestId found in logs");
    }

    /// @dev Fulfills the most recent VRF request that was emitted by performUpkeep()
    function fulfillRandomnessForLastRequest() internal {
        uint256 requestId = _getLastRequestIdFromRecordedLogs();
        VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5).fulfillRandomWords(
            requestId,
            address(mysteryBox)
        );
    }

    // ---------------------------------------------------------------------
    // Force VRF to return a specific "random" number so we can choose a winner
    // ---------------------------------------------------------------------
    function fulfillRandomnessWithValue(uint256 forcedRandomWord) internal {
        // Get the last emitted VRF request ID
        uint256 requestId = _getLastRequestIdFromRecordedLogs();

        // Prepare the randomWords array expected by the mock
        uint256[] memory randomWords = new uint256[](1);
        randomWords[0] = 123;

        // Fulfill manually using the mock’s helper function
        VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5)
            .fulfillRandomWordsWithOverride(
                requestId,
                address(mysteryBox),
                randomWords
            );
    }

    ///////////////////////// TESTS ////////////////////////////////
    function testInitialState() public {
        assertEq(mysteryBoxFee, MYSTERY_BOX_FEE);
    }

    function testIntervalIsCorrect() public {
        assertEq(automationUpdateInterval, INTERVAL);
    }

    function testPlayerCannotBuyWithInsufficientETH() public {
        vm.prank(PLAYER);
        vm.expectRevert(MysteryBox.MysteryBox__sendMoreEthToGetBox.selector);
        mysteryBox.chooseMysteryBox(4);
    }

    function testPlayerEntryUpdatesState() public {
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        assertEq(mysteryBox.getPlayerAt(0), PLAYER);
        assertEq(address(mysteryBox).balance, MYSTERY_BOX_FEE);
    }

    function testBuyMysteryBoxEmitsEvent() public {
        vm.prank(PLAYER);
        vm.expectEmit(true, false, false, true);
        emit MysteryBox.MysteryBoxEnter(PLAYER);

        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);
    }

    function testRequestRandomWordsIsCalled() public {
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        // Move forward enough to trigger upkeep
        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);

        (bool upkeepNeeded, ) = mysteryBox.checkUpkeep("");
        assertTrue(upkeepNeeded);
    }

    function testPerformUpkeepTriggersVRFRequest() public {
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);
        console2.log("1");
        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);
        console2.log("2");
        vm.recordLogs();
        mysteryBox.performUpkeep("");

        console2.log("3");

        // Check for VRF request event
        Vm.Log[] memory logs = vm.getRecordedLogs();
        // VRF event
        console2.log("4");
        bytes32 requestId = logs[1].topics[1];
        console2.log("5");
        assertTrue(uint256(requestId) > 0);
    }

    function testFulfillRandomWordsRewardsWinner() public {
        vm.startPrank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);
        vm.stopPrank();

        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);

        vm.recordLogs();
        mysteryBox.performUpkeep("");

        Vm.Log[] memory logs = vm.getRecordedLogs();
        bytes32 requestId = logs[1].topics[1];

        // Fulfill random words through the VRF mock
        VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5).fulfillRandomWords(
            uint256(requestId),
            address(mysteryBox)
        );

        assertEq(mysteryBox.getRecentWinner(), PLAYER);
    }

    function testCheckUpkeepReturnsFalseIfNotEnoughTime() public {
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        (bool upkeepNeeded, ) = mysteryBox.checkUpkeep("");
        assertFalse(upkeepNeeded);
    }

    function testCheckUpkeepReturnsFalseIfNoPlayers() public {
        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);

        (bool upkeepNeeded, ) = mysteryBox.checkUpkeep("");
        assertFalse(upkeepNeeded);
    }

    function testFulfillRandomWordsCanOnlyBeCalledByVRF() public {
        // ARRANGE: Set up the state so a request exists (necessary for a valid fulfillment attempt)
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);

        // Perform upkeep to generate the requestId (this also changes the state to ONGOING)
        mysteryBox.performUpkeep("");

        // Use a placeholder requestId and create a valid array of random words
        uint256 requestId = 12345;
        uint256[] memory randomWords = new uint256[](1);
        randomWords[0] = 123;

        vm.prank(PLAYER);
        vm.expectRevert();
        VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5).fulfillRandomWords(
            requestId,
            address(mysteryBox)
        );
    }

    function testPerformUpkeepRevertsIfNotEnoughTime() public {
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        // Not enough time passed
        vm.expectRevert(
            abi.encodeWithSignature(
                "MysteryBox__UpKeepNotNeeded(uint256,uint256,uint256)",
                MYSTERY_BOX_FEE, // The first argument
                1, // The second argument (one player)
                0 // The third argument (time elapsed is 0)
            )
        );
        mysteryBox.performUpkeep("");
    }

    function testWinnerReceivesNftAndContractKeepsFees() public {
        // ARRANGE: player buys one box
        uint256 balanceBeforeBuy = PLAYER.balance;
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        // After buy the contract should hold the fee
        assertEq(address(mysteryBox).balance, MYSTERY_BOX_FEE);

        // Move time forward and trigger upkeep -> request VRF
        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);

        vm.recordLogs();
        mysteryBox.performUpkeep("");

        // Get the requestId from logs (performUpkeep emits the request event)
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 requestId = uint256(logs[1].topics[1]);

        // ACT: VRF mock fulfills the randomness
        VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5).fulfillRandomWords(
            requestId,
            address(mysteryBox)
        );

        // ASSERT: the NFT (token id 0) was minted to PLAYER
        // - ERC721 ownerOf is the canonical way to check NFT ownership
        assertEq(mysteryBox.ownerOf(0), PLAYER);

        // ASSERT: contract still holds the collected fee (no ETH paid out)
        assertEq(address(mysteryBox).balance, MYSTERY_BOX_FEE);

        // OPTIONAL: check tokenCounter advanced to 1
        // (if you have a getter for tokenCounter, use it; otherwise check next token can't exist)
        // assertEq(mysteryBox.getTokenCounter(), 1);
    }

    function testMultiplePlayersCanEnter() public {
        address p1 = PLAYER;
        address p2 = PLAYER2;

        vm.prank(p1);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        vm.prank(p2);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(5);

        assertEq(mysteryBox.getNumberOfPlayers(), 2);
        assertEq(mysteryBox.getPlayerAt(0), p1);
        assertEq(mysteryBox.getPlayerAt(1), p2);
    }

    function testCannotEnterWhileCalculating() public {
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);

        vm.recordLogs();
        mysteryBox.performUpkeep("");

        vm.expectRevert(MysteryBox.MysteryBox__LotteryNotOpen.selector);
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);
    }

    function testWinnerGetsNFT() public {
        // Player buys
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        // Time passes
        vm.warp(block.timestamp + automationUpdateInterval + 1);
        vm.roll(block.number + 1);

        // Perform upkeep (VRF request created)
        vm.recordLogs();
        mysteryBox.performUpkeep("");

        // Extract requestId
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256 requestId = uint256(logs[1].topics[1]);

        // Fulfill randomness using mock
        VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5).fulfillRandomWords(
            requestId,
            address(mysteryBox)
        );

        // NFT minted?
        uint256 ownerTokenBalance = mysteryBox.balanceOf(PLAYER);
        assertEq(ownerTokenBalance, 1);

        // tokenId = 0
        assertEq(mysteryBox.ownerOf(0), PLAYER);
    }

    function testTokenIdIncrements() public {
        vm.startPrank(PLAYER);

        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);
        advanceTimeAndUpkeep();
        fulfillRandomnessForLastRequest();

        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);
        advanceTimeAndUpkeep();
        fulfillRandomnessForLastRequest();

        vm.stopPrank();

        assertEq(mysteryBox.ownerOf(0), PLAYER);
        assertEq(mysteryBox.ownerOf(1), PLAYER);
    }

    function testNoEthPrizeIsDistributed() public {
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4);

        uint256 balanceBefore = PLAYER.balance;

        advanceTimeAndUpkeep();
        fulfillRandomnessForLastRequest();

        uint256 balanceAfter = PLAYER.balance;

        // Player should NOT receive ETH rewards
        assertEq(balanceAfter, balanceBefore);
    }

    function testOnlyWinnerGetsNFT() public {
        // ARRANGE: Set up three players with card numbers 1, 2, and 3
        vm.prank(PLAYER);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(1); // PLAYER gets card #1 (Index 0)
        vm.prank(PLAYER2);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(2); // PLAYER2 gets card #2 (Index 1)
        vm.prank(PLAYER3);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(3); // PLAYER3 gets card #3 (Index 2)
        vm.prank(PLAYER4);
        mysteryBox.chooseMysteryBox{value: MYSTERY_BOX_FEE}(4); // PLAYER4 gets card #4 (Index 3)

        // 1. Advance time and trigger performUpkeep
        advanceTimeAndUpkeep();

        // 2. Capture the requestId from the logs
        Vm.Log[] memory logs = vm.getRecordedLogs();
        // Assuming the VRF event is logs[1] after starting the logs in advanceTimeAndUpkeep
        uint256 requestId = uint256(logs[1].topics[1]);
        assertTrue(requestId > 0, "Request ID must be valid.");

        // 3. Define the desired random number (MUST be an array for the mock)
        uint256[] memory mockRandomWords = new uint256[](1);

        // We want the winner index to be 1 (PLAYER2).
        // If length is 3, randomWords[0] % 3 must equal 1.
        // Setting it to 1 is the easiest way to guarantee this (1 % 3 = 1).
        mockRandomWords[0] = 0;

        // ACT: Simulate the VRF Coordinator calling back.
        VRFCoordinatorV2_5Mock(vrfCoordinatorV2_5).fulfillRandomWords(
            requestId, // 1. The ID of the request
            address(mysteryBox) // 2. The consumer contract address
            // mockRandomWords // 3. The random number array
        );

        // ASSERT: Check the NFT balances
        assertEq(
            mysteryBox.balanceOf(PLAYER2),
            1,
            "Only PLAYER2 should have 1 NFT."
        );
        assertEq(mysteryBox.balanceOf(PLAYER), 0, "PLAYER should have 0 NFTs.");
        assertEq(
            mysteryBox.balanceOf(PLAYER3),
            0,
            "PLAYER3 should have 0 NFTs."
        );
    }
}
