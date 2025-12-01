// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {console2 as console} from "forge-std/console2.sol";
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";
import {AutomationCompatibleInterface} from "@chainlink/contracts/src/v0.8/automation/interfaces/AutomationCompatibleInterface.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";

contract MysteryBox is
    ERC721,
    VRFConsumerBaseV2Plus,
    AutomationCompatibleInterface
{
    // Idea

    // Each user joining the raffle picks a “card” or a “number” when they enter.

    // The smart contract (or backend) has a hidden random number generated via VRF for the round.

    // At draw time, the system checks which card/number matches the VRF number.

    // That user wins the NFT.

    // the states the lottery can have
    enum MysteryBoxState {
        OPEN,
        ONGOING
    }

    /* Errors */
    error MysteryBox__sendMoreEthToGetBox();
    error MysteryBox__LotteryNotOpen();
    error MysteryBox__UpKeepNotNeeded(
        uint256 balance,
        uint256 players,
        uint256 state
    );

    // variables
    uint256 private immutable i_mysteryBoxFee;
    address private s_recentWinner;
    address payable[] private s_players;
    uint256[] private s_cardNumbers;
    MysteryBoxState private s_MysteryBoxState;
    uint256 private s_lastTimeStamp;
    string private s_boxSvgImageUri;

    uint256 private i_subscriptionId;
    uint256 private i_interval;
    uint32 private i_callbackGasLimit;
    bytes32 private i_keyHash;
    uint16 private constant REQUEST_CONFIRMATIONS = 3;
    uint32 private constant NUM_WORDS = 1;

    // variables to keep track of the NFT
    uint256 private s_tokenCounter;
    mapping(uint256 => address) s_tokenIdToOwner;

    /* Events */
    event MysteryBoxEnter(address indexed player);
    event RequestedRaffleWinner(uint256 indexed requestId);
    event WinnerPicked(address indexed winner);

    mapping(uint256 => address) mysteryBoxNumberToUser;

    constructor(
        uint256 mysteryBoxFee,
        uint256 subscriptionId,
        bytes32 keyHash,
        uint256 interval,
        uint32 callbackGasLimit,
        address vrfCoordinatorV2,
        string memory boxSvgImageUri
    ) VRFConsumerBaseV2Plus(vrfCoordinatorV2) ERC721("MysteryBox", "MD") {
        i_mysteryBoxFee = mysteryBoxFee;
        i_callbackGasLimit = callbackGasLimit;
        i_keyHash = keyHash;
        i_subscriptionId = subscriptionId;
        i_interval = interval;
        s_MysteryBoxState = MysteryBoxState.OPEN;
        s_lastTimeStamp = block.timestamp;
        s_boxSvgImageUri = boxSvgImageUri;
        s_tokenCounter = 0;
    }

    // function for the user to choose a mystery box
    // pay the entrance fee
    // check if the lottery is open
    // join the raffle with the chosen mystery box
    // user joins the players
    // emit the user that joined
    function chooseMysteryBox(uint256 boxNumber) public payable {
        // check if the amount is less than the mystery box fee
        if (msg.value < i_mysteryBoxFee) {
            revert MysteryBox__sendMoreEthToGetBox();
        }
        // check if the raffle is open
        if (s_MysteryBoxState != MysteryBoxState.OPEN) {
            revert MysteryBox__LotteryNotOpen();
        }
        // Prevent duplicate box picks if desired
        require(
            mysteryBoxNumberToUser[boxNumber] == address(0),
            "Box already taken"
        );
        // if the lottery is open, then join the lottery with the mysteryBox Number
        mysteryBoxNumberToUser[boxNumber] = msg.sender;
        // add the card numnber to the card number array
        s_cardNumbers.push(boxNumber);
        // add the user to the players array
        s_players.push(payable(msg.sender));
        // emit the message
        emit MysteryBoxEnter(msg.sender);
    }

    // for the contract to automatically check the contract for when to start a lottery
    function checkUpkeep(
        bytes memory /* checkData */
    )
        public
        view
        override
        returns (bool upkeepNeeded, bytes memory /* performData */)
    {
        bool isOpen = MysteryBoxState.OPEN == s_MysteryBoxState;
        bool timePassed = ((block.timestamp - s_lastTimeStamp) > i_interval);
        bool hasPlayers = s_players.length > 0;
        bool hasBalance = address(this).balance > 0;
        // check if all this are true in order to tell the chainlink to choose a winner for the raffle
        upkeepNeeded = (timePassed && isOpen && hasBalance && hasPlayers);
        return (upkeepNeeded, "0x0");
    }

    // function to perfrom the upkeep
    // checks if the checkUpkeep returns true
    // if yes, then close the lottery (make the lottery state calculating)
    // get the random number from the VRF
    function performUpkeep(bytes calldata /* performData */) external override {
        (bool upkeepNeeded, ) = checkUpkeep("");
        // check if the contract needs to perform function to choose a winner
        if (!upkeepNeeded) {
            revert MysteryBox__UpKeepNotNeeded(
                address(this).balance,
                s_players.length,
                uint256(s_MysteryBoxState)
            );
        }
        // if the raffle is in the process of picking a winner
        // make the raffle state equal calculating
        s_MysteryBoxState = MysteryBoxState.ONGOING;
        // Will revert if subscription is not set and funded.
        uint256 requestId = s_vrfCoordinator.requestRandomWords(
            VRFV2PlusClient.RandomWordsRequest({
                keyHash: i_keyHash,
                subId: i_subscriptionId,
                requestConfirmations: REQUEST_CONFIRMATIONS,
                callbackGasLimit: i_callbackGasLimit,
                numWords: NUM_WORDS,
                extraArgs: VRFV2PlusClient._argsToBytes(
                    // Set nativePayment to true to pay for VRF requests with Sepolia ETH instead of LINK
                    VRFV2PlusClient.ExtraArgsV1({nativePayment: false})
                )
            })
        );
        emit RequestedRaffleWinner(requestId);
    }

    // function to mint the NFT
    function mintNft(address winner) internal {
        // safely send the ntf with the id to the person who minted the nft
        _safeMint(winner, s_tokenCounter);
        // save the nft id with the winner
        s_tokenIdToOwner[s_tokenCounter] = winner;
        s_tokenCounter++;
    }

    // check the user that got the number correctly
    // after getting the user, then give the user the nft
    function fulfillRandomWords(
        uint256 /* requestId */,
        uint256[] calldata randomWords
    ) internal override {
        // get the index of the winner
        console.log("s_cardNumbers length:", s_cardNumbers.length);
        for (uint i = 0; i < s_cardNumbers.length; i++) {
            console.log("Card number", i, "=", s_cardNumbers[i]);
            console.log(
                "Owner",
                i,
                "=",
                mysteryBoxNumberToUser[s_cardNumbers[i]]
            );
        }

        uint256 winningNumberIndex = randomWords[0] % s_cardNumbers.length;
        console.log("Random number:", randomWords[0]);
        console.log("Winning index:", winningNumberIndex);

        // get the number itself
        uint256 winningIndexNumber = s_cardNumbers[winningNumberIndex];
        // get the number owner
        address recentWinner = mysteryBoxNumberToUser[winningIndexNumber];
        s_recentWinner = recentWinner;
        // reset the variables
        for (uint256 i = 0; i < s_cardNumbers.length; i++) {
            delete mysteryBoxNumberToUser[s_cardNumbers[i]];
        }
        delete s_cardNumbers;
        s_players = new address payable[](0);
        s_cardNumbers = new uint256[](0);
        s_lastTimeStamp = block.timestamp;
        s_MysteryBoxState = MysteryBoxState.OPEN;
        // emit the winner address for the frontend
        emit WinnerPicked(recentWinner);
        // mint the nft to them
        mintNft(recentWinner);
    }

    function _baseURI() internal view virtual override returns (string memory) {
        return "data:application/json;base64,";
    }

    // details for sites that are approved to use the nft to get about the nft
    function tokenURI(
        uint256 tokenId
    ) public view override returns (string memory) {
        return
            string(
                abi.encodePacked(
                    _baseURI(),
                    Base64.encode(
                        bytes(
                            abi.encodePacked(
                                '{"name":"',
                                name(),
                                '", "description":"This is the NFT from the mysteryBox lottery, 100% on Chain!", ',
                                '"attributes": [{"trait_type": "mystery", "value": 100}], "image":"',
                                s_boxSvgImageUri,
                                '"}'
                            )
                        )
                    )
                )
            );
    }

    // ------------------------
    // GETTERS FOR IMMUTABLES
    // ------------------------

    function getMysteryBoxFee() public view returns (uint256) {
        return i_mysteryBoxFee;
    }

    function getSubscriptionId() public view returns (uint256) {
        return i_subscriptionId;
    }

    function getCallbackGasLimit() public view returns (uint32) {
        return i_callbackGasLimit;
    }

    function getKeyHash() public view returns (bytes32) {
        return i_keyHash;
    }

    function getInterval() public view returns (uint256) {
        return i_interval;
    }

    function getRequestConfirmations() public pure returns (uint16) {
        return REQUEST_CONFIRMATIONS;
    }

    function getNumWords() public pure returns (uint32) {
        return NUM_WORDS;
    }

    function getPlayerAt(uint256 index) public view returns (address) {
        return s_players[index];
    }

    function getNumberOfPlayers() public view returns (uint256) {
        return s_players.length;
    }

    function getRecentWinner() public view returns (address) {
        return s_recentWinner;
    }
}
