using System.IO;
using System.Xml;

class Feeds
{
    XmlReader Open(Stream body) => XmlReader.Create(body, new XmlReaderSettings { DtdProcessing = DtdProcessing.Parse });

    XmlReader OpenSafely(Stream body) => XmlReader.Create(body, new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit });
}
