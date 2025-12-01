// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Script, console2} from "forge-std/Script.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {MysteryBox} from "../src/MysteryBox.sol";
import {HelperConfig} from "./HelperConfig.s.sol";
import {CreateSubscription, FundSubscription, AddConsumer} from "./Interactions.s.sol";

contract DeployMysteryBox is Script {
    function run() external returns (MysteryBox, HelperConfig) {
        // Load the NFT SVG
        string memory boxSvg = vm.readFile("images/mysteryBox.svg");

        // Deploy the helper config
        HelperConfig helperConfig = new HelperConfig();
        AddConsumer addConsumer = new AddConsumer();
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();
        vm.startBroadcast(config.account);
        console2.log("Deploying to account:", config.account);
        if (config.subscriptionId == 0) {
            CreateSubscription createSubscription = new CreateSubscription();
            (
                config.subscriptionId,
                config.vrfCoordinatorV2_5
            ) = createSubscription.createSubscription(
                config.vrfCoordinatorV2_5,
                config.account
            );

            FundSubscription fundSubscription = new FundSubscription();
            fundSubscription.fundSubscription(
                config.vrfCoordinatorV2_5,
                config.subscriptionId,
                config.link,
                config.account
            );

            helperConfig.setConfig(block.chainid, config);
        } else {
            console2.log(
                "Using existing subscription with id:",
                config.subscriptionId
            );
            helperConfig.setConfig(block.chainid, config);
        }

        console2.log("Using VRF Coordinator:", config.vrfCoordinatorV2_5);
        console2.log("KeyHash:", uint256(config.keyHash));

        // Deploy MysteryBox directly (no subscription)

        MysteryBox mysteryBox = new MysteryBox(
            config.mysteryBoxFee,
            config.subscriptionId,
            config.keyHash,
            config.automationUpdateInterval,
            config.callbackGasLimit,
            config.vrfCoordinatorV2_5,
            svgToUri(boxSvg)
        );
        vm.stopBroadcast();

        console2.log("MysteryBox deployed at:", address(mysteryBox));
        // We already have a broadcast in here
        addConsumer.addConsumer(
            address(mysteryBox),
            config.vrfCoordinatorV2_5,
            config.subscriptionId,
            config.account
        );
        return (mysteryBox, helperConfig);
    }

    // Utility function: convert SVG to base64 URI
    function svgToUri(string memory svg) public pure returns (string memory) {
        string memory baseUri = "data:image/svg+xml;base64,";
        string memory svgBase64Encoded = Base64.encode(bytes(svg));
        return string(abi.encodePacked(baseUri, svgBase64Encoded));
    }
}
