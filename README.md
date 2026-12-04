# Revelnaut's Pixel Converter

Revelnaut's Pixel Converter (RPC) is an extension plugin for Aseprite that gives you a simplified workflow for converting photos into palette limited pixelart images. It packs a bunch of settings into one neat dialog and you can instantly preview the changes.

![Cat](./doc/pixelcat.png)
![Dialog](./doc/dialog.png)

Below are some examples of the kind of results you can get with it.

![Horse](./doc/horse.png)
![Fruit](./doc/fruit.png)
![Cow](./doc/cow.png)

## Installation

1. Go to [releases](https://github.com/Revelnaut/RPC/releases)
2. Download the latest **rpc.aseprite-extension** file
3. Execute **rpc.aseprite-extension**
4. When Aseprite prompts you with the installation, click **Install**

## Usage

1. Open the image you want to convert in Aseprite
2. Load the color palette you wish to use
3. Go to **Edit > FX > Conver to Pixel Art**
4. Select and preview the properties you want to apply
5. Click **OK** to apply the effect and close the window

When you run the **Convert to Pixel Art** command you may get a security prompt from Aseprite. This is because the plugin needs to read the dithering pattern PNG-files from its own directory. The plugin only needs read access. If you choose **Don't show this specific alert again for this script** and then press **Allow Read Access** this pop-up won't disturb you again.

![Security prompt](./doc/security_prompt.png)

## Attributions

Bayer matrices for dithering are provided by https://github.com/tromero/BayerMatrix

Sample image sources
- https://pixabay.com/photos/cat-pet-animal-tabby-cat-300572/
- https://www.pexels.com/photo/vibrant-still-life-of-exotic-fruits-and-vegetables-37304356/
- https://www.pexels.com/photo/cowboy-riding-a-horse-on-the-river-9899960/
- https://www.pexels.com/photo/white-and-brown-cow-near-mountain-during-daytime-205001/