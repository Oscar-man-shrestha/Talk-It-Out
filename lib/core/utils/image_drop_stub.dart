/// Not on the web: there is no page to drop or paste images onto.
typedef DroppedImage = ({List<int> bytes, String filename});

void Function() watchDroppedImages(void Function(DroppedImage image) onImage) =>
    () {};
