// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Script} from "forge-std/Script.sol";
import {MysteryBox} from "../src/MysteryBox.sol";
import {HelperConfig} from "./HelperConfig.s.sol";
import {AddConsumer, CreateSubscription, FundSubscription} from "../script/Interactions.s.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";

contract DeployMysteryBox is Script {
    function run() external returns (MysteryBox, HelperConfig) {
        // get the nft svg
        string memory boxSvg = vm.readFile("../images/mysteryBox.svg");
        // deploy the helper config
        HelperConfig helperConfig = new HelperConfig();
        // deploy the Add consumer contract
        AddConsumer addConsumer = new AddConsumer();
        // get the config
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();

        if (config.subscriptionId == 0) {
            // create a subscription
            CreateSubscription createSubscription = new CreateSubscription();
            (
                config.subscriptionId,
                config.vrfCoordinatorV2_5
            ) = createSubscription.createSubscription(
                config.vrfCoordinatorV2_5,
                config.account
            );
            // fund the subscription
            FundSubscription fundSubscription = new FundSubscription();
            fundSubscription.fundSubscription(
                config.vrfCoordinatorV2_5,
                config.subscriptionId,
                config.link,
                config.account
            );
            helperConfig.setConfig(block.chainid, config);
        }

        vm.startBroadcast(config.account);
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
        // add consumer
        addConsumer.addConsumer(
            address(mysteryBox),
            config.vrfCoordinatorV2_5,
            config.subscriptionId,
            config.account
        );

        return (mysteryBox, helperConfig);
    }

    // function get the nft details
    function svgToUri(string memory svg) public pure returns (string memory) {
        string memory baseUri = "data:image/svg+xml;base64,";
        string memory svgBase64Encoded = Base64.encode(
            bytes(string(abi.encodePacked(svg)))
        );

        return string(abi.encodePacked(baseUri, svgBase64Encoded));
    }
}
